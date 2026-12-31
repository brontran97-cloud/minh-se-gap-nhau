-- Mình Sẽ Gặp Nhau — MVP schema and security baseline
-- Requires Supabase Auth and the pgcrypto extension.
create extension if not exists pgcrypto with schema extensions;

create table if not exists public.couples (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  created_by uuid not null references auth.users(id)
);

create table if not exists public.couple_members (
  couple_id uuid not null references public.couples(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null default 'member' check (role = 'member'),
  joined_at timestamptz not null default now(),
  primary key (couple_id, user_id)
);

-- MVP invariant: one active couple per user.
create unique index if not exists couple_members_one_couple_per_user
  on public.couple_members(user_id);

create table if not exists public.invitations (
  id uuid primary key default gen_random_uuid(),
  couple_id uuid not null references public.couples(id) on delete cascade,
  token_hash text not null unique check (token_hash ~ '^[0-9a-f]{64}$'),
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  redeemed_at timestamptz,
  redeemed_by uuid references auth.users(id),
  check ((redeemed_at is null) = (redeemed_by is null))
);

create index if not exists invitations_active_by_couple
  on public.invitations(couple_id, expires_at)
  where redeemed_at is null;

create table if not exists public.reunion_plans (
  id uuid primary key default gen_random_uuid(),
  couple_id uuid not null unique references public.couples(id) on delete cascade,
  title text,
  reunion_at timestamptz not null,
  timezone_id text not null,
  local_datetime timestamp without time zone not null,
  updated_by uuid not null references auth.users(id),
  updated_at timestamptz not null default now()
);

create table if not exists public.reunion_history (
  id uuid primary key default gen_random_uuid(),
  operation_id uuid not null unique,
  couple_id uuid not null references public.couples(id) on delete cascade,
  plan_id uuid not null references public.reunion_plans(id) on delete cascade,
  actor_user_id uuid not null references auth.users(id),
  previous_reunion_at timestamptz,
  new_reunion_at timestamptz not null,
  previous_timezone_id text,
  new_timezone_id text not null,
  created_at timestamptz not null default now()
);

create index if not exists reunion_history_couple_created
  on public.reunion_history(couple_id, created_at desc);

-- Security-definer helper avoids recursive RLS evaluation on couple_members.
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
    where cm.couple_id = p_couple_id
      and cm.user_id = auth.uid()
  );
$$;

revoke all on function public.is_couple_member(uuid) from public;
grant execute on function public.is_couple_member(uuid) to authenticated;

-- Serialize member inserts per couple, then enforce the two-person cap.
create or replace function public.enforce_two_couple_members()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  member_count integer;
begin
  perform pg_advisory_xact_lock(hashtextextended(new.couple_id::text, 0));

  select count(*) into member_count
  from public.couple_members
  where couple_id = new.couple_id;

  if member_count >= 2 then
    raise exception 'couple_already_has_two_members'
      using errcode = '23514';
  end if;

  return new;
end;
$$;

drop trigger if exists couple_members_enforce_two on public.couple_members;
create trigger couple_members_enforce_two
before insert on public.couple_members
for each row execute function public.enforce_two_couple_members();

-- Create a couple and its first membership atomically.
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

  if exists (select 1 from public.couple_members where user_id = caller_id) then
    raise exception 'user_already_paired' using errcode = '23505';
  end if;

  insert into public.couples(created_by)
  values (caller_id)
  returning id into new_couple_id;

  insert into public.couple_members(couple_id, user_id)
  values (new_couple_id, caller_id);

  return new_couple_id;
end;
$$;

revoke all on function public.create_couple() from public;
grant execute on function public.create_couple() to authenticated;

-- The app generates a high-entropy token, hashes it with SHA-256 locally,
-- and shares the raw token only with the invitee. Only the hash is stored here.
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
  where user_id = caller_id;

  if caller_couple_id is null then
    raise exception 'couple_not_found' using errcode = 'P0002';
  end if;

  if (select count(*) from public.couple_members where couple_id = caller_couple_id) >= 2 then
    raise exception 'couple_already_has_two_members' using errcode = '23514';
  end if;

  insert into public.invitations(couple_id, token_hash, created_by, expires_at)
  values (caller_couple_id, p_token_hash, caller_id, p_expires_at)
  returning id into new_invitation_id;

  return new_invitation_id;
end;
$$;

revoke all on function public.create_invitation(text, timestamptz) from public;
grant execute on function public.create_invitation(text, timestamptz) to authenticated;

-- Redeem is single-use and serialized on the invitation row.
create or replace function public.redeem_invitation(p_token_hash text)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  caller_id uuid := auth.uid();
  invite_row public.invitations%rowtype;
begin
  if caller_id is null then
    raise exception 'authentication_required' using errcode = '28000';
  end if;

  if p_token_hash is null or p_token_hash !~ '^[0-9a-f]{64}$' then
    raise exception 'invalid_invitation' using errcode = '22023';
  end if;

  if exists (select 1 from public.couple_members where user_id = caller_id) then
    raise exception 'user_already_paired' using errcode = '23505';
  end if;

  select * into invite_row
  from public.invitations
  where token_hash = p_token_hash
  for update;

  if not found
     or invite_row.redeemed_at is not null
     or invite_row.expires_at <= now() then
    raise exception 'invitation_invalid_expired_or_used' using errcode = '22023';
  end if;

  insert into public.couple_members(couple_id, user_id)
  values (invite_row.couple_id, caller_id);

  update public.invitations
  set redeemed_at = now(), redeemed_by = caller_id
  where id = invite_row.id;

  return invite_row.couple_id;
end;
$$;

revoke all on function public.redeem_invitation(text) from public;
grant execute on function public.redeem_invitation(text) to authenticated;

-- One atomic operation updates the canonical plan and appends its audit row.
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

  if not exists (select 1 from pg_timezone_names where name = p_timezone_id) then
    raise exception 'invalid_timezone_id' using errcode = '22023';
  end if;

  if (p_local_datetime at time zone p_timezone_id) <> p_reunion_at then
    raise exception 'local_datetime_timezone_mismatch' using errcode = '22023';
  end if;

  select couple_id into caller_couple_id
  from public.couple_members
  where user_id = caller_id;

  if caller_couple_id is null then
    raise exception 'couple_not_found' using errcode = 'P0002';
  end if;

  -- Lock the couple row so two concurrent writers serialize.
  perform 1 from public.couples where id = caller_couple_id for update;

  -- Idempotent retry: return the already committed plan for this operation.
  select plan_id into existing_plan_id
  from public.reunion_history
  where operation_id = p_operation_id
    and couple_id = caller_couple_id
    and actor_user_id = caller_id;

  if existing_plan_id is not null then
    return existing_plan_id;
  end if;

  select * into plan_row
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
    insert into public.reunion_plans(
      couple_id, reunion_at, timezone_id, local_datetime, updated_by
    )
    values (
      caller_couple_id, p_reunion_at, p_timezone_id, p_local_datetime, caller_id
    )
    returning * into plan_row;
  end if;

  insert into public.reunion_history(
    operation_id, couple_id, plan_id, actor_user_id,
    previous_reunion_at, new_reunion_at,
    previous_timezone_id, new_timezone_id
  )
  values (
    p_operation_id, caller_couple_id, plan_row.id, caller_id,
    previous_at, p_reunion_at,
    previous_timezone, p_timezone_id
  );

  return plan_row.id;
end;
$$;

revoke all on function public.save_reunion_plan(timestamptz, text, timestamp without time zone, uuid) from public;
grant execute on function public.save_reunion_plan(timestamptz, text, timestamp without time zone, uuid) to authenticated;

-- Enable RLS. Clients receive read-only access to their couple's records;
-- all writes go through the transaction-safe RPC functions above.
alter table public.couples enable row level security;
alter table public.couple_members enable row level security;
alter table public.invitations enable row level security;
alter table public.reunion_plans enable row level security;
alter table public.reunion_history enable row level security;

drop policy if exists couples_select_member on public.couples;
create policy couples_select_member on public.couples
for select to authenticated
using (public.is_couple_member(id));

drop policy if exists couple_members_select_member on public.couple_members;
create policy couple_members_select_member on public.couple_members
for select to authenticated
using (public.is_couple_member(couple_id));

drop policy if exists reunion_plans_select_member on public.reunion_plans;
create policy reunion_plans_select_member on public.reunion_plans
for select to authenticated
using (public.is_couple_member(couple_id));

drop policy if exists reunion_history_select_member on public.reunion_history;
create policy reunion_history_select_member on public.reunion_history
for select to authenticated
using (public.is_couple_member(couple_id));

-- No client policies are created for invitations: invitation creation and
-- redemption are exposed only through the authenticated RPCs.
revoke all on public.couples from anon, authenticated;
revoke all on public.couple_members from anon, authenticated;
revoke all on public.invitations from anon, authenticated;
revoke all on public.reunion_plans from anon, authenticated;
revoke all on public.reunion_history from anon, authenticated;

grant select on public.couples to authenticated;
grant select on public.couple_members to authenticated;
grant select on public.reunion_plans to authenticated;
grant select on public.reunion_history to authenticated;
