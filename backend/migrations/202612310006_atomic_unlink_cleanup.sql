-- Atomic unlink plus retryable private-media cleanup.
-- The authenticated RPC immediately revokes shared access and removes shared database rows.
-- Storage objects are removed asynchronously by the service-role Edge Function.
-- Personal profiles and profile avatars are intentionally retained.

create table if not exists public.couple_cleanup_jobs (
  id uuid primary key default gen_random_uuid(),
  couple_id uuid not null,
  status text not null default 'pending'
    check (status in ('pending', 'processing', 'completed')),
  storage_keys text[] not null default '{}',
  attempt_count integer not null default 0,
  lease_expires_at timestamptz,
  last_error text,
  created_at timestamptz not null default now(),
  completed_at timestamptz
);

create index if not exists couple_cleanup_jobs_pending
  on public.couple_cleanup_jobs(status, created_at)
  where status in ('pending', 'processing');

alter table public.couple_cleanup_jobs enable row level security;
revoke all on public.couple_cleanup_jobs from anon, authenticated;
grant select, insert, update, delete on public.couple_cleanup_jobs to service_role;

create or replace function public.end_couple()
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  caller_id uuid := auth.uid();
  caller_couple_id uuid;
  object_keys text[];
begin
  if caller_id is null then
    raise exception 'authentication_required' using errcode = '28000';
  end if;

  select couple_id
    into caller_couple_id
  from public.couple_members
  where user_id = caller_id
    and is_active;

  if caller_couple_id is null then
    raise exception 'active_couple_not_found' using errcode = 'P0002';
  end if;

  -- All shared writers use this same row lock and re-check active membership.
  perform 1
  from public.couples
  where id = caller_couple_id
  for update;

  if not exists (
    select 1
    from public.couple_members
    where couple_id = caller_couple_id
      and user_id = caller_id
      and is_active
  ) then
    raise exception 'active_couple_not_found' using errcode = 'P0002';
  end if;

  -- Include uploaded-but-not-published objects as well as published Moments.
  select coalesce(array_agg(object.name), '{}'::text[])
    into object_keys
  from storage.objects object
  where object.bucket_id = 'couple-moments'
    and object.name like caller_couple_id::text || '/%';

  insert into public.couple_cleanup_jobs(couple_id, storage_keys)
  values (caller_couple_id, object_keys);

  -- Revoke access before returning. Historical membership rows remain inactive.
  update public.couple_members
  set is_active = false
  where couple_id = caller_couple_id
    and is_active;

  update public.invitations
  set expires_at = now()
  where couple_id = caller_couple_id
    and redeemed_at is null
    and expires_at > now();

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

  return caller_couple_id;
end;
$$;

revoke all on function public.end_couple() from public;
grant execute on function public.end_couple() to authenticated;

-- Worker-only RPCs. A lease makes abandoned jobs retryable after worker crashes.
create or replace function public.claim_couple_cleanup_job()
returns table (
  job_id uuid,
  couple_id uuid,
  storage_keys text[],
  attempt_count integer
)
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  claimed_id uuid;
begin
  if coalesce(auth.role(), '') <> 'service_role' then
    raise exception 'service_role_required' using errcode = '42501';
  end if;

  select job.id
    into claimed_id
  from public.couple_cleanup_jobs job
  where job.status = 'pending'
     or (job.status = 'processing' and job.lease_expires_at < now())
  order by job.created_at
  for update skip locked
  limit 1;

  if claimed_id is null then
    return;
  end if;

  return query
  update public.couple_cleanup_jobs job
  set status = 'processing',
      attempt_count = job.attempt_count + 1,
      lease_expires_at = now() + interval '5 minutes',
      last_error = null
  where job.id = claimed_id
  returning job.id, job.couple_id, job.storage_keys, job.attempt_count;
end;
$$;

create or replace function public.complete_couple_cleanup_job(p_job_id uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if coalesce(auth.role(), '') <> 'service_role' then
    raise exception 'service_role_required' using errcode = '42501';
  end if;

  update public.couple_cleanup_jobs
  set status = 'completed',
      storage_keys = '{}'::text[],
      lease_expires_at = null,
      last_error = null,
      completed_at = now()
  where id = p_job_id
    and status = 'processing';

  if not found then
    raise exception 'cleanup_job_not_processing' using errcode = 'P0002';
  end if;
end;
$$;

create or replace function public.fail_couple_cleanup_job(
  p_job_id uuid,
  p_error text
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if coalesce(auth.role(), '') <> 'service_role' then
    raise exception 'service_role_required' using errcode = '42501';
  end if;

  update public.couple_cleanup_jobs
  set status = 'pending',
      lease_expires_at = null,
      last_error = left(coalesce(p_error, 'unknown_storage_cleanup_error'), 1000)
  where id = p_job_id
    and status = 'processing';

  if not found then
    raise exception 'cleanup_job_not_processing' using errcode = 'P0002';
  end if;
end;
$$;

revoke all on function public.claim_couple_cleanup_job() from public, anon, authenticated;
revoke all on function public.complete_couple_cleanup_job(uuid) from public, anon, authenticated;
revoke all on function public.fail_couple_cleanup_job(uuid, text) from public, anon, authenticated;

grant execute on function public.claim_couple_cleanup_job() to service_role;
grant execute on function public.complete_couple_cleanup_job(uuid) to service_role;
grant execute on function public.fail_couple_cleanup_job(uuid, text) to service_role;
