-- Atomic unlink and durable private-media cleanup.
-- The shared space is deleted in one transaction. Personal accounts and profile
-- data remain. Storage deletion is performed by an authenticated, retryable worker.

create table if not exists public.couple_cleanup_jobs (
  id uuid primary key default gen_random_uuid(),
  couple_id uuid,
  requested_by uuid not null,
  status text not null default 'pending'
    check (status in ('pending', 'processing', 'completed')),
  storage_keys text[] not null default '{}'::text[],
  attempt_count integer not null default 0,
  lease_expires_at timestamptz,
  last_error text,
  created_at timestamptz not null default now(),
  completed_at timestamptz
);

alter table public.couple_cleanup_jobs enable row level security;

revoke all on public.couple_cleanup_jobs from public, anon, authenticated, service_role;

create index if not exists couple_cleanup_jobs_by_owner
  on public.couple_cleanup_jobs(requested_by, created_at)
  where status in ('pending', 'processing');

create index if not exists couple_cleanup_jobs_oldest
  on public.couple_cleanup_jobs(created_at)
  where status in ('pending', 'processing');

-- The caller can discover only their own unfinished cleanup IDs. The object
-- paths, couple ID and other users' jobs are never returned to the client.
create or replace function public.get_my_pending_couple_cleanup_jobs()
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select job.id
  from public.couple_cleanup_jobs job
  where job.requested_by = (select auth.uid())
    and job.status in ('pending', 'processing')
  order by job.created_at;
$$;

revoke all on function public.get_my_pending_couple_cleanup_jobs()
  from public, anon;
grant execute on function public.get_my_pending_couple_cleanup_jobs()
  to authenticated;

-- A Storage upload takes a KEY SHARE lock on the couple row. The unlink RPC
-- takes an UPDATE lock on the same row. This serializes uploads against unlink:
-- an upload either commits before object enumeration, or is rejected after unlink.
create or replace function public.can_upload_couple_moment(
  p_couple_id uuid,
  p_owner_user_id uuid
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_owner_user_id is distinct from (select auth.uid()) then
    return false;
  end if;

  perform 1
  from public.couples couple
  where couple.id = p_couple_id
  for key share;

  if not found then
    return false;
  end if;

  return exists (
    select 1
    from public.couple_members member
    where member.couple_id = p_couple_id
      and member.user_id = p_owner_user_id
      and member.is_active
  );
end;
$$;

revoke all on function public.can_upload_couple_moment(uuid, uuid) from public, anon;
grant execute on function public.can_upload_couple_moment(uuid, uuid) to authenticated;

drop policy if exists couple_moments_upload_own on storage.objects;
create policy couple_moments_upload_own
  on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'couple-moments'
    and coalesce(array_length(storage.foldername(name), 1), 0) = 2
    and public.can_upload_couple_moment(
      ((storage.foldername(name))[1])::uuid,
      ((storage.foldername(name))[2])::uuid
    )
  );

-- Storage performs final object-metadata writes in its own transaction. This
-- trigger holds the couple KEY SHARE lock through that transaction, closing
-- the gap between an upload policy check and the actual object-row insert.
create or replace function public.enforce_couple_moment_object_write()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  folder_parts text[];
  couple_id uuid;
  owner_user_id uuid;
begin
  if new.bucket_id <> 'couple-moments' then
    return new;
  end if;

  folder_parts := storage.foldername(new.name);
  if coalesce(array_length(folder_parts, 1), 0) <> 2 then
    raise exception 'invalid_couple_moment_storage_key' using errcode = '22023';
  end if;

  couple_id := folder_parts[1]::uuid;
  owner_user_id := folder_parts[2]::uuid;

  if not public.can_upload_couple_moment(couple_id, owner_user_id) then
    raise exception 'active_couple_required' using errcode = '42501';
  end if;

  return new;
end;
$$;

revoke all on function public.enforce_couple_moment_object_write()
  from public, anon, authenticated;

drop trigger if exists couple_moments_object_write_authorization on storage.objects;
create trigger couple_moments_object_write_authorization
before insert or update of bucket_id, name on storage.objects
for each row
when (new.bucket_id = 'couple-moments')
execute function public.enforce_couple_moment_object_write();

-- Enqueue cleanup before revoking membership or deleting the couple.
-- Return the cleanup-job ID, not the old couple ID, so the iOS client can verify
-- that the exact job created by this unlink is completed.
create or replace function public.end_couple()
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller_id uuid := auth.uid();
  caller_couple_id uuid;
  cleanup_job_id uuid;
  object_keys text[];
begin
  if caller_id is null then
    raise exception 'authentication_required' using errcode = '28000';
  end if;

  select member.couple_id
    into caller_couple_id
  from public.couple_members member
  where member.user_id = caller_id
    and member.is_active;

  if caller_couple_id is null then
    raise exception 'active_couple_not_found' using errcode = 'P0002';
  end if;

  -- Every shared-data writer and Storage upload serializes against this lock.
  perform 1
  from public.couples couple
  where couple.id = caller_couple_id
  for update;

  if not exists (
    select 1
    from public.couple_members member
    where member.couple_id = caller_couple_id
      and member.user_id = caller_id
      and member.is_active
  ) then
    raise exception 'active_couple_not_found' using errcode = 'P0002';
  end if;

  -- Include published Moments and uploaded-but-not-published media.
  select coalesce(array_agg(object.name), '{}'::text[])
    into object_keys
  from storage.objects object
  where object.bucket_id = 'couple-moments'
    and object.name like caller_couple_id::text || '/%';

  insert into public.couple_cleanup_jobs (
    couple_id,
    requested_by,
    storage_keys
  )
  values (
    caller_couple_id,
    caller_id,
    object_keys
  )
  returning id into cleanup_job_id;

  -- Revoke access and remove every shared record. The personal accounts,
  -- profiles and profile-avatars bucket are deliberately not touched.
  update public.couple_members
  set is_active = false
  where couple_id = caller_couple_id
    and is_active;

  delete from public.moments
  where couple_id = caller_couple_id;

  delete from public.reunion_history
  where couple_id = caller_couple_id;

  delete from public.reunion_plans
  where couple_id = caller_couple_id;

  delete from public.relationship_history
  where couple_id = caller_couple_id;

  delete from public.relationship_profiles
  where couple_id = caller_couple_id;

  delete from public.invitations
  where couple_id = caller_couple_id;

  -- Cascades remove all couple_members and prevents an empty shared-space
  -- record from remaining after the relationship has been unlinked.
  delete from public.couples
  where id = caller_couple_id;

  return cleanup_job_id;
end;
$$;

revoke all on function public.end_couple() from public, anon;
grant execute on function public.end_couple() to authenticated;

-- Worker RPCs are executable only by the service role. The Edge Function
-- authenticates the user or service caller before invoking these functions.
create or replace function public.claim_couple_cleanup_job(
  p_requesting_user_id uuid default null,
  p_job_id uuid default null
)
returns table (
  job_id uuid,
  couple_id uuid,
  storage_keys text[],
  attempt_count integer,
  already_completed boolean
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  claimed_id uuid;
begin
  select job.id
    into claimed_id
  from public.couple_cleanup_jobs job
  where (
      p_job_id is not null
      and job.id = p_job_id
      and job.status = 'completed'
      and (p_requesting_user_id is null or job.requested_by = p_requesting_user_id)
    )
    or (
      (p_requesting_user_id is null or job.requested_by = p_requesting_user_id)
      and (p_job_id is null or job.id = p_job_id)
      and (
        job.status = 'pending'
        or (
          job.status = 'processing'
          and job.lease_expires_at <= pg_catalog.now()
        )
      )
    )
  order by job.created_at
  limit 1
  for update skip locked;

  if claimed_id is null then
    return;
  end if;

  if exists (
    select 1
    from public.couple_cleanup_jobs job
    where job.id = claimed_id
      and job.status = 'completed'
  ) then
    return query
    select job.id, job.couple_id, job.storage_keys, job.attempt_count, true
    from public.couple_cleanup_jobs job
    where job.id = claimed_id;
    return;
  end if;

  return query
  update public.couple_cleanup_jobs job
  set status = 'processing',
      attempt_count = job.attempt_count + 1,
      lease_expires_at = pg_catalog.now() + interval '5 minutes',
      last_error = null
  where job.id = claimed_id
  returning job.id, job.couple_id, job.storage_keys, job.attempt_count, false;
end;
$$;

create or replace function public.complete_couple_cleanup_job(p_job_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.couple_cleanup_jobs
  set status = 'completed',
      couple_id = null,
      storage_keys = '{}'::text[],
      lease_expires_at = null,
      last_error = null,
      completed_at = pg_catalog.now()
  where id = p_job_id
    and status = 'processing';

  if not found then
    raise exception 'cleanup_job_not_processing' using errcode = 'P0002';
  end if;
end;
$$;

create or replace function public.fail_couple_cleanup_job(p_job_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.couple_cleanup_jobs
  set status = 'pending',
      lease_expires_at = null,
      last_error = 'storage_remove_failed'
  where id = p_job_id
    and status = 'processing';

  if not found then
    raise exception 'cleanup_job_not_processing' using errcode = 'P0002';
  end if;
end;
$$;

revoke all on function public.claim_couple_cleanup_job(uuid, uuid)
  from public, anon, authenticated;
revoke all on function public.complete_couple_cleanup_job(uuid)
  from public, anon, authenticated;
revoke all on function public.fail_couple_cleanup_job(uuid)
  from public, anon, authenticated;

grant execute on function public.claim_couple_cleanup_job(uuid, uuid) to service_role;
grant execute on function public.complete_couple_cleanup_job(uuid) to service_role;
grant execute on function public.fail_couple_cleanup_job(uuid) to service_role;
