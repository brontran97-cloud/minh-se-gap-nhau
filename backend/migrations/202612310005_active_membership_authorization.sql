-- Require an active couple membership for every shared-space mutation and read.
-- This closes the stale-membership access left by the original MVP RPCs and profile
-- policies after migration 202612310004_pairing_lifecycle.sql marks members inactive.
--
-- Source migration only. It has NOT been applied to a Supabase project.

-- A former member must not be able to change the reunion plan or append history.
create or replace function public.save_reunion_plan(
  p_reunion_at timestamptz,
  p_timezone_id text,
  p_local_datetime timestamp without time zone,
  p_operation_id uuid
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  caller_id uuid := auth.uid();
  caller_couple_id uuid;
  plan_row public.reunion_plans%rowtype;
  previous_at timestamptz;
  previous_timezone text;
  existing_plan_id uuid;
begin
  if caller_id is null then
    raise exception 'authentication_required' using errcode = '28000';
  end if;

  if p_operation_id is null
     or p_reunion_at is null
     or p_timezone_id is null
     or p_local_datetime is null then
    raise exception 'required_input_missing' using errcode = '22023';
  end if;

  if p_reunion_at <= now() then
    raise exception 'reunion_date_must_be_in_future' using errcode = '22023';
  end if;

  if not exists (
    select 1 from pg_timezone_names where name = p_timezone_id
  ) then
    raise exception 'invalid_timezone_id' using errcode = '22023';
  end if;

  if (p_local_datetime at time zone p_timezone_id) <> p_reunion_at then
    raise exception 'local_datetime_timezone_mismatch' using errcode = '22023';
  end if;

  select couple_id
    into caller_couple_id
  from public.couple_members
  where user_id = caller_id
    and is_active;

  if caller_couple_id is null then
    raise exception 'active_couple_required' using errcode = '42501';
  end if;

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
    raise exception 'active_couple_required' using errcode = '42501';
  end if;

  select plan_id
    into existing_plan_id
  from public.reunion_history
  where operation_id = p_operation_id
    and couple_id = caller_couple_id
    and actor_user_id = caller_id;

  if existing_plan_id is not null then
    return existing_plan_id;
  end if;

  select *
    into plan_row
  from public.reunion_plans
  where couple_id = caller_couple_id
  for update;

  if found then
    previous_at := plan_row.reunion_at;
    previous_timezone := plan_row.timezone_id;

    update public.reunion_plans
    set reunion_at = p_reunion_at,
        timezone_id = p_timezone_id,
        local_datetime = p_local_datetime,
        updated_by = caller_id,
        updated_at = now()
    where id = plan_row.id;
  else
    insert into public.reunion_plans (
      couple_id,
      reunion_at,
      timezone_id,
      local_datetime,
      updated_by
    )
    values (
      caller_couple_id,
      p_reunion_at,
      p_timezone_id,
      p_local_datetime,
      caller_id
    )
    returning * into plan_row;
  end if;

  insert into public.reunion_history (
    operation_id,
    couple_id,
    plan_id,
    actor_user_id,
    previous_reunion_at,
    new_reunion_at,
    previous_timezone_id,
    new_timezone_id
  )
  values (
    p_operation_id,
    caller_couple_id,
    plan_row.id,
    caller_id,
    previous_at,
    p_reunion_at,
    previous_timezone,
    p_timezone_id
  );

  return plan_row.id;
end;
$$;

revoke all on function public.save_reunion_plan(
  timestamptz, text, timestamp without time zone, uuid
) from public;
grant execute on function public.save_reunion_plan(
  timestamptz, text, timestamp without time zone, uuid
) to authenticated;

-- A former member must not change the relationship start date or its history.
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
  where cm.user_id = caller_id
    and cm.is_active;

  if caller_couple_id is null then
    raise exception 'active_couple_required' using errcode = '42501';
  end if;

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
    raise exception 'active_couple_required' using errcode = '42501';
  end if;

  select rh.id
    into new_history_id
  from public.relationship_history rh
  where rh.operation_id = p_operation_id
    and rh.couple_id = caller_couple_id
    and rh.actor_user_id = caller_id;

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

-- A former member cannot publish new media into an inactive shared space.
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
  where cm.user_id = caller_id
    and cm.is_active;

  if caller_couple_id is null then
    raise exception 'active_couple_required' using errcode = '42501';
  end if;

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
    raise exception 'active_couple_required' using errcode = '42501';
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

-- A moment can only be deleted while its author is still an active member
-- of the same couple. Retrying a successful delete remains idempotent.
create or replace function public.soft_delete_moment(p_moment_id uuid)
returns text
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  caller_id uuid := auth.uid();
  caller_couple_id uuid;
  object_key text;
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
    raise exception 'active_couple_required' using errcode = '42501';
  end if;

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
    raise exception 'active_couple_required' using errcode = '42501';
  end if;

  update public.moments
  set deleted_at = now()
  where id = p_moment_id
    and couple_id = caller_couple_id
    and author_user_id = caller_id
    and deleted_at is null
  returning storage_key into object_key;

  if object_key is null then
    select m.storage_key
      into object_key
    from public.moments m
    where m.id = p_moment_id
      and m.couple_id = caller_couple_id
      and m.author_user_id = caller_id
      and m.deleted_at is not null;
  end if;

  if object_key is null then
    raise exception 'moment_not_found_or_not_owned' using errcode = '42501';
  end if;

  return object_key;
end;
$$;

revoke all on function public.soft_delete_moment(uuid) from public;
grant execute on function public.soft_delete_moment(uuid) to authenticated;

-- Retain personal profiles, but stop exposing a former partner's profile.
drop policy if exists profiles_select_self_or_partner on public.profiles;
create policy profiles_select_self_or_partner
  on public.profiles
  for select to authenticated
  using (
    user_id = auth.uid()
    or exists (
      select 1
      from public.couple_members viewer
      join public.couple_members profile_owner
        on profile_owner.couple_id = viewer.couple_id
      where viewer.user_id = auth.uid()
        and viewer.is_active
        and profile_owner.user_id = profiles.user_id
        and profile_owner.is_active
    )
  );

-- Apply the same active-membership rule to private avatar reads.
drop policy if exists profile_avatars_read_self_or_partner on storage.objects;
create policy profile_avatars_read_self_or_partner
  on storage.objects
  for select to authenticated
  using (
    bucket_id = 'profile-avatars'
    and coalesce(array_length(storage.foldername(name), 1), 0) = 1
    and exists (
      select 1
      from public.profiles profile_owner
      where profile_owner.user_id::text = (storage.foldername(name))[1]
        and profile_owner.avatar_storage_key = name
        and (
          profile_owner.user_id = auth.uid()
          or exists (
            select 1
            from public.couple_members viewer
            join public.couple_members owner_membership
              on owner_membership.couple_id = viewer.couple_id
            where viewer.user_id = auth.uid()
              and viewer.is_active
              and owner_membership.user_id = profile_owner.user_id
              and owner_membership.is_active
          )
        )
    )
  );


-- Serialize invitation creation with unlink. Re-check membership after taking
-- the same couple-row lock used by end_couple and invitation redemption.
create or replace function public.create_invitation(
  p_token_hash text,
  p_expires_at timestamptz
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  caller_id uuid := auth.uid();
  caller_couple_id uuid;
  new_invitation_id uuid;
begin
  if caller_id is null then
    raise exception 'authentication_required' using errcode = '28000';
  end if;

  if p_token_hash is null or p_token_hash !~ '^[0-9a-f]{64}$' then
    raise exception 'invalid_invitation_token_hash' using errcode = '22023';
  end if;

  if p_expires_at <= now() or p_expires_at > now() + interval '24 hours' then
    raise exception 'invalid_invitation_expiry' using errcode = '22023';
  end if;

  select couple_id
    into caller_couple_id
  from public.couple_members
  where user_id = caller_id
    and is_active;

  if caller_couple_id is null then
    raise exception 'active_couple_required' using errcode = 'P0002';
  end if;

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
    raise exception 'active_couple_required' using errcode = '42501';
  end if;

  if (
    select count(*)
    from public.couple_members
    where couple_id = caller_couple_id
      and is_active
  ) >= 2 then
    raise exception 'couple_already_has_two_members' using errcode = '23514';
  end if;

  update public.invitations
  set expires_at = now()
  where couple_id = caller_couple_id
    and redeemed_at is null
    and expires_at > now();

  insert into public.invitations (
    couple_id,
    token_hash,
    created_by,
    expires_at
  )
  values (
    caller_couple_id,
    p_token_hash,
    caller_id,
    p_expires_at
  )
  returning id into new_invitation_id;

  return new_invitation_id;
end;
$$;

revoke all on function public.create_invitation(text, timestamptz) from public;
grant execute on function public.create_invitation(text, timestamptz) to authenticated;

-- Re-check after acquiring the couple lock so simultaneous unlink requests
-- cannot both report success for the same already-ended relationship.
create or replace function public.end_couple()
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  caller_id uuid := auth.uid();
  caller_couple_id uuid;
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

  update public.couple_members
  set is_active = false
  where couple_id = caller_couple_id
    and is_active;

  update public.invitations
  set expires_at = now()
  where couple_id = caller_couple_id
    and redeemed_at is null
    and expires_at > now();

  return caller_couple_id;
end;
$$;

revoke all on function public.end_couple() from public;
grant execute on function public.end_couple() to authenticated;
