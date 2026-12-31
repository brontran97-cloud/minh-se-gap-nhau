-- Personal profiles for the two-member private couple space.
-- Source migration only: apply after 202612310001_initial_mvp.sql
-- and after a Supabase project has been provisioned and reviewed.

create table if not exists public.profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null,
  avatar_storage_key text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint profiles_display_name_valid check (
    display_name = btrim(display_name)
    and char_length(display_name) between 1 and 40
  ),
  constraint profiles_avatar_key_owned check (
    avatar_storage_key is null
    or avatar_storage_key ~ (
      '^' || user_id::text || '/avatar(-[0-9a-f-]{36})?\.(jpg|jpeg|png|webp)$'
    )
  )
);

create or replace function public.set_profile_updated_at()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

revoke all on function public.set_profile_updated_at() from public;

drop trigger if exists profiles_set_updated_at on public.profiles;
create trigger profiles_set_updated_at
before update on public.profiles
for each row execute function public.set_profile_updated_at();

alter table public.profiles enable row level security;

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
        and profile_owner.user_id = profiles.user_id
    )
  );

drop policy if exists profiles_insert_self on public.profiles;
create policy profiles_insert_self
  on public.profiles
  for insert to authenticated
  with check (user_id = auth.uid());

drop policy if exists profiles_update_self on public.profiles;
create policy profiles_update_self
  on public.profiles
  for update to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

revoke all on public.profiles from anon, authenticated;
grant select, insert, update on public.profiles to authenticated;

-- Avatar keys use: <user_id>/avatar-<uuid>.jpg.
-- The bucket remains private; partner reads are authorized through couple membership.
insert into storage.buckets (
  id,
  name,
  public,
  file_size_limit,
  allowed_mime_types
)
values (
  'profile-avatars',
  'profile-avatars',
  false,
  2097152,
  array['image/jpeg', 'image/png', 'image/webp']
)
on conflict (id) do update
  set public = false,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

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
              and owner_membership.user_id = profile_owner.user_id
          )
        )
    )
  );

drop policy if exists profile_avatars_insert_self on storage.objects;
create policy profile_avatars_insert_self
  on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'profile-avatars'
    and (storage.foldername(name))[1] = auth.uid()::text
    and coalesce(array_length(storage.foldername(name), 1), 0) = 1
    and name ~ (
      '^' || auth.uid()::text || '/avatar(-[0-9a-f-]{36})?\.(jpg|jpeg|png|webp)$'
    )
  );

drop policy if exists profile_avatars_update_self on storage.objects;
create policy profile_avatars_update_self
  on storage.objects
  for update to authenticated
  using (
    bucket_id = 'profile-avatars'
    and (storage.foldername(name))[1] = auth.uid()::text
    and coalesce(array_length(storage.foldername(name), 1), 0) = 1
  )
  with check (
    bucket_id = 'profile-avatars'
    and (storage.foldername(name))[1] = auth.uid()::text
    and coalesce(array_length(storage.foldername(name), 1), 0) = 1
    and name ~ (
      '^' || auth.uid()::text || '/avatar(-[0-9a-f-]{36})?\.(jpg|jpeg|png|webp)$'
    )
  );

drop policy if exists profile_avatars_delete_self on storage.objects;
create policy profile_avatars_delete_self
  on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'profile-avatars'
    and (storage.foldername(name))[1] = auth.uid()::text
    and coalesce(array_length(storage.foldername(name), 1), 0) = 1
  );
