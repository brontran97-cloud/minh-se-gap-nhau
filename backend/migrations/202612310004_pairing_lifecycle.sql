-- Pairing lifecycle: exactly two active members and an explicit, atomic unlink operation.
-- Source migration only. Apply after 202612310001_initial_mvp.sql and only after
-- the owner provisions and approves a Supabase project.

alter table public.couple_members
  add column if not exists is_active boolean not null default true;

drop index if exists public.couple_members_one_couple_per_user;
create unique index if not exists couple_members_one_active_couple_per_user
  on public.couple_members(user_id)
  where is_active;

create or replace function public.is_couple_member(p_couple_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.couple_members cm
    join public.couples c on c.id = cm.couple_id
    where cm.couple_id = p_couple_id
      and cm.user_id = auth.uid()
      and cm.is_active
  );
$$;

revoke all on function public.is_couple_member(uuid) from public;
grant execute on function public.is_couple_member(uuid) to authenticated;

create or replace function public.enforce_two_couple_members()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  active_member_count integer;
begin
  if not new.is_active then
    return new;
  end if;

  perform pg_advisory_xact_lock(hashtextextended(new.couple_id::text, 0));
  select count(*) into active_member_count
  from public.couple_members
  where couple_id = new.couple_id and is_active;

  if active_member_count >= 2 then
    raise exception 'couple_already_has_two_members' using errcode = '23514';
  end if;
  return new;
end;
$$;

drop trigger if exists couple_members_enforce_two on public.couple_members;
create trigger couple_members_enforce_two
before insert or update of is_active on public.couple_members
for each row execute function public.enforce_two_couple_members();

create or replace function public.create_couple()
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  caller_id uuid := auth.uid();
  new_couple_id uuid;
begin
  if caller_id is null then
    raise exception 'authentication_required' using errcode = '28000';
  end if;
  if exists (
    select 1 from public.couple_members
    where user_id = caller_id and is_active
  ) then
    raise exception 'user_already_paired' using errcode = '23505';
  end if;

  insert into public.couples(created_by) values (caller_id)
  returning id into new_couple_id;

  insert into public.couple_members(couple_id, user_id, is_active)
  values (new_couple_id, caller_id, true);
  return new_couple_id;
end;
$$;

revoke all on function public.create_couple() from public;
grant execute on function public.create_couple() to authenticated;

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

  select couple_id into caller_couple_id
  from public.couple_members
  where user_id = caller_id and is_active;

  if caller_couple_id is null then
    raise exception 'active_couple_required' using errcode = 'P0002';
  end if;

  perform 1 from public.couples where id = caller_couple_id for update;
  if (select count(*) from public.couple_members
      where couple_id = caller_couple_id and is_active) >= 2 then
    raise exception 'couple_already_has_two_members' using errcode = '23514';
  end if;

  update public.invitations
  set expires_at = now()
  where couple_id = caller_couple_id and redeemed_at is null and expires_at > now();

  insert into public.invitations(couple_id, token_hash, created_by, expires_at)
  values (caller_couple_id, p_token_hash, caller_id, p_expires_at)
  returning id into new_invitation_id;
  return new_invitation_id;
end;
$$;

revoke all on function public.create_invitation(text, timestamptz) from public;
grant execute on function public.create_invitation(text, timestamptz) to authenticated;

create or replace function public.redeem_invitation(p_token_hash text)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  caller_id uuid := auth.uid();
  invite_row public.invitations%rowtype;
  target_couple_id uuid;
  active_member_count integer;
begin
  if caller_id is null then
    raise exception 'authentication_required' using errcode = '28000';
  end if;
  if p_token_hash is null or p_token_hash !~ '^[0-9a-f]{64}$' then
    raise exception 'invalid_invitation' using errcode = '22023';
  end if;
  if exists (
    select 1 from public.couple_members
    where user_id = caller_id and is_active
  ) then
    raise exception 'user_already_paired' using errcode = '23505';
  end if;

  -- Read the target couple first, then lock couple before invitation.
  -- This lock order matches create_invitation and prevents lock inversion.
  select couple_id into target_couple_id
  from public.invitations
  where token_hash = p_token_hash;

  if target_couple_id is null then
    raise exception 'invitation_invalid_expired_or_used' using errcode = '22023';
  end if;

  perform 1 from public.couples where id = target_couple_id for update;

  select * into invite_row
  from public.invitations
  where token_hash = p_token_hash
  for update;

  if not found
     or invite_row.couple_id <> target_couple_id
     or invite_row.redeemed_at is not null
     or invite_row.expires_at <= now() then
    raise exception 'invitation_invalid_expired_or_used' using errcode = '22023';
  end if;

  select count(*) into active_member_count
  from public.couple_members
  where couple_id = invite_row.couple_id and is_active;

  if active_member_count <> 1 then
    raise exception 'couple_is_not_waiting_for_one_member' using errcode = '23514';
  end if;

  insert into public.couple_members(couple_id, user_id, is_active)
  values (invite_row.couple_id, caller_id, true);

  update public.invitations
  set redeemed_at = now(), redeemed_by = caller_id
  where id = invite_row.id;
  return invite_row.couple_id;
end;
$$;

revoke all on function public.redeem_invitation(text) from public;
grant execute on function public.redeem_invitation(text) to authenticated;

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

  select couple_id into caller_couple_id
  from public.couple_members
  where user_id = caller_id and is_active;

  if caller_couple_id is null then
    raise exception 'active_couple_not_found' using errcode = 'P0002';
  end if;

  perform 1 from public.couples where id = caller_couple_id for update;

  update public.couple_members
  set is_active = false
  where couple_id = caller_couple_id and is_active;

  update public.invitations
  set expires_at = now()
  where couple_id = caller_couple_id and redeemed_at is null and expires_at > now();

  return caller_couple_id;
end;
$$;

revoke all on function public.end_couple() from public;
grant execute on function public.end_couple() to authenticated;
