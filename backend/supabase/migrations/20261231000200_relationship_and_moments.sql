-- Relationship milestones and private photo moments.
-- Apply only after the initial MVP migration and after a Supabase project is provisioned.
-- This migration is committed as source; it has NOT been applied to any database.

create table if not exists public.relationship_profiles (
  couple_id uuid primary key references public.couples(id) on delete cascade,
  relationship_start_date date not null,
  timezone_id text not null,
  updated_by uuid not null references auth.users(id),
  updated_at timestamptz not null default now()
);

create table if not exists public.relationship_history (
  id uuid primary key default gen_random_uuid(),
  operation_id uuid not null unique,
  couple_id uuid not null references public.couples(id) on delete cascade,
  actor_user_id uuid not null references auth.users(id),
  previous_start_date date,
  new_start_date date not null,
  timezone_id text not null,
  created_at timestamptz not null default now()
);

create index if not exists relationship_history_couple_created
  on public.relationship_history(couple_id, created_at desc);

create table if not exists public.moments (
  id uuid primary key,
  couple_id uuid not null references public.couples(id) on delete cascade,
  author_user_id uuid not null references auth.users(id),
  storage_key text not null unique,
  caption text check (caption is null or char_length(caption) <= 500),
  place_label text check (place_label is null or char_length(place_label) <= 180),
  location_shared boolean not null default false,
  created_at timestamptz not null default now(),
  deleted_at timestamptz,
  check (location_shared or place_label is null),
  check (
    storage_key ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}/[0-9a-f-]{36}\.(jpg|jpeg|png|webp|heic)$'
  )
);

create index if not exists moments_couple_created
  on public.moments(couple_id, created_at desc)
  where deleted_at is null;

alter table public.relationship_profiles enable row level security;
alter table public.relationship_history enable row level security;
alter table public.moments enable row level security;

drop policy if exists relationship_profiles_select_member on public.relationship_profiles;
create policy relationship_profiles_select_member
  on public.relationship_profiles
  for select to authenticated
  using (public.is_couple_member(couple_id));

drop policy if exists relationship_history_select_member on public.relationship_history;
create policy relationship_history_select_member
  on public.relationship_history
  for select to authenticated
  using (public.is_couple_member(couple_id));

drop policy if exists moments_select_member on public.moments;
create policy moments_select_member
  on public.moments
  for select to authenticated
  using (
    deleted_at is null
    and public.is_couple_member(couple_id)
  );

-- Explicit table grants complement RLS. Clients can read only rows allowed by the policies above.
revoke all on public.relationship_profiles from anon, authenticated;
revoke all on public.relationship_history from anon, authenticated;
revoke all on public.moments from anon, authenticated;

grant select on public.relationship_profiles to authenticated;
grant select on public.relationship_history to authenticated;
grant select on public.moments to authenticated;

-- No direct client INSERT/UPDATE/DELETE policies are created for these tables.
-- All mutations are performed through the security-definer functions below.

create or replace function public.save_relationship_start_date(
  p_operation_id uuid,
  p_relationship_start_date date,
  p_timezone_id text
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  caller_id uuid := auth.uid();
  caller_couple_id uuid;
  previous_date date;
  new_history_id uuid;
begin
  if caller_id is null then
    raise exception 'authentication_required' using errcode = '28000';
  end if;

  if p_operation_id is null or p_relationship_start_date is null then
    raise exception 'invalid_relationship_date_request' using errcode = '22023';
  end if;

  if p_timezone_id is null or not exists (
    select 1 from pg_timezone_names where name = p_timezone_id
  ) then
    raise exception 'invalid_timezone_id' using errcode = '22023';
  end if;

  select cm.couple_id
    into caller_couple_id
  from public.couple_members cm
  where cm.user_id = caller_id;

  if caller_couple_id is null then
    raise exception 'couple_membership_required' using errcode = '42501';
  end if;

  -- Serialize date changes per couple and make operation retries idempotent.
  perform pg_advisory_xact_lock(hashtextextended(caller_couple_id::text, 1));

  select rh.id
    into new_history_id
  from public.relationship_history rh
  where rh.operation_id = p_operation_id;

  if new_history_id is not null then
    return new_history_id;
  end if;

  if p_relationship_start_date > (now() at time zone p_timezone_id)::date then
    raise exception 'relationship_start_date_cannot_be_in_future'
      using errcode = '22023';
  end if;

  select rp.relationship_start_date
    into previous_date
  from public.relationship_profiles rp
  where rp.couple_id = caller_couple_id
  for update;

  insert into public.relationship_profiles (
    couple_id,
    relationship_start_date,
    timezone_id,
    updated_by,
    updated_at
  )
  values (
    caller_couple_id,
    p_relationship_start_date,
    p_timezone_id,
    caller_id,
    now()
  )
  on conflict (couple_id) do update
    set relationship_start_date = excluded.relationship_start_date,
        timezone_id = excluded.timezone_id,
        updated_by = excluded.updated_by,
        updated_at = excluded.updated_at;

  insert into public.relationship_history (
    operation_id,
    couple_id,
    actor_user_id,
    previous_start_date,
    new_start_date,
    timezone_id
  )
  values (
    p_operation_id,
    caller_couple_id,
    caller_id,
    previous_date,
    p_relationship_start_date,
    p_timezone_id
  )
  returning id into new_history_id;

  return new_history_id;
end;
$$;

revoke all on function public.save_relationship_start_date(uuid, date, text) from public;
grant execute on function public.save_relationship_start_date(uuid, date, text) to authenticated;

-- The client uploads first to a private couple/user/moment-key path.
-- This RPC then creates visible metadata only after storage upload succeeds.
create or replace function public.publish_moment(
  p_moment_id uuid,
  p_storage_key text,
  p_caption text default null,
  p_place_label text default null,
  p_location_shared boolean default false
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  caller_id uuid := auth.uid();
  caller_couple_id uuid;
  normalized_caption text := nullif(btrim(p_caption), '');
  normalized_place text := nullif(btrim(p_place_label), '');
begin
  if caller_id is null then
    raise exception 'authentication_required' using errcode = '28000';
  end if;

  if p_moment_id is null or p_storage_key is null then
    raise exception 'invalid_moment_request' using errcode = '22023';
  end if;

  if normalized_caption is not null and char_length(normalized_caption) > 500 then
    raise exception 'moment_caption_too_long' using errcode = '22023';
  end if;

  if normalized_place is not null and char_length(normalized_place) > 180 then
    raise exception 'moment_place_too_long' using errcode = '22023';
  end if;

  if not p_location_shared and normalized_place is not null then
    raise exception 'place_requires_explicit_sharing' using errcode = '22023';
  end if;

  select cm.couple_id
    into caller_couple_id
  from public.couple_members cm
  where cm.user_id = caller_id;

  if caller_couple_id is null then
    raise exception 'couple_membership_required' using errcode = '42501';
  end if;

  if p_storage_key !~ (
    '^' || caller_couple_id::text || '/' || caller_id::text || '/' ||
    p_moment_id::text || '\.(jpg|jpeg|png|webp|heic)$'
  ) then
    raise exception 'moment_storage_key_not_owned_by_caller' using errcode = '42501';
  end if;

  if not exists (
    select 1
    from storage.objects object
    where object.bucket_id = 'couple-moments'
      and object.name = p_storage_key
  ) then
    raise exception 'moment_media_not_uploaded' using errcode = 'P0002';
  end if;

  insert into public.moments (
    id,
    couple_id,
    author_user_id,
    storage_key,
    caption,
    place_label,
    location_shared
  )
  values (
    p_moment_id,
    caller_couple_id,
    caller_id,
    p_storage_key,
    normalized_caption,
    normalized_place,
    p_location_shared
  )
  on conflict (id) do nothing;

  if not exists (
    select 1
    from public.moments m
    where m.id = p_moment_id
      and m.couple_id = caller_couple_id
      and m.author_user_id = caller_id
      and m.storage_key = p_storage_key
      and m.deleted_at is null
  ) then
    raise exception 'moment_id_already_used' using errcode = '23505';
  end if;

  return p_moment_id;
end;
$$;

revoke all on function public.publish_moment(uuid, text, text, text, boolean) from public;
grant execute on function public.publish_moment(uuid, text, text, text, boolean) to authenticated;

-- Soft-delete the moment metadata first. The returned key can then be removed
-- from Storage by the signed-in author. The storage policy below permits only
-- that author to delete their own object.
create or replace function public.soft_delete_moment(p_moment_id uuid)
returns text
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  caller_id uuid := auth.uid();
  object_key text;
begin
  if caller_id is null then
    raise exception 'authentication_required' using errcode = '28000';
  end if;

  update public.moments
    set deleted_at = now()
  where id = p_moment_id
    and author_user_id = caller_id
    and deleted_at is null
  returning storage_key into object_key;

  if object_key is null then
    select m.storage_key into object_key
    from public.moments m
    where m.id = p_moment_id and m.author_user_id = caller_id and m.deleted_at is not null;
  end if;

  if object_key is null then
    raise exception 'moment_not_found_or_not_owned' using errcode = '42501';
  end if;

  return object_key;
end;
$$;

revoke all on function public.soft_delete_moment(uuid) from public;
grant execute on function public.soft_delete_moment(uuid) to authenticated;

-- Private media bucket. File keys use couple_id/user_id/moment_id.extension.
insert into storage.buckets (
  id,
  name,
  public,
  file_size_limit,
  allowed_mime_types
)
values (
  'couple-moments',
  'couple-moments',
  false,
  5242880,
  array['image/jpeg', 'image/png', 'image/webp', 'image/heic']
)
on conflict (id) do update
  set public = false,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists couple_moments_read on storage.objects;
create policy couple_moments_read
  on storage.objects
  for select to authenticated
  using (
    bucket_id = 'couple-moments'
    and public.is_couple_member(((storage.foldername(name))[1])::uuid)
    and exists (
      select 1 from public.moments moment
      where moment.storage_key = name and moment.deleted_at is null
    )
  );

drop policy if exists couple_moments_upload_own on storage.objects;
create policy couple_moments_upload_own
  on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'couple-moments'
    and public.is_couple_member(((storage.foldername(name))[1])::uuid)
    and (storage.foldername(name))[2] = auth.uid()::text
    and coalesce(array_length(storage.foldername(name), 1), 0) = 2
  );

drop policy if exists couple_moments_delete_own on storage.objects;
create policy couple_moments_delete_own
  on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'couple-moments'
    and public.is_couple_member(((storage.foldername(name))[1])::uuid)
    and (storage.foldername(name))[2] = auth.uid()::text
    and coalesce(array_length(storage.foldername(name), 1), 0) = 2
  );
