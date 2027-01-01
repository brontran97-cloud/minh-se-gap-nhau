-- Enable Postgres Changes for the couple-scoped shared-space tables.
-- Clients still receive only rows authorized by the existing RLS policies.

do $$
declare
  target_table text;
  shared_tables text[] := array[
    'public.moments',
    'public.reunion_plans',
    'public.relationship_profiles',
    'public.couple_members'
  ];
begin
  if not exists (
    select 1
    from pg_catalog.pg_publication
    where pubname = 'supabase_realtime'
  ) then
    raise notice 'supabase_realtime publication is not available; skipping publication setup';
    return;
  end if;

  foreach target_table in array shared_tables loop
    if not exists (
      select 1
      from pg_catalog.pg_publication_tables
      where pubname = 'supabase_realtime'
        and schemaname = split_part(target_table, '.', 1)
        and tablename = split_part(target_table, '.', 2)
    ) then
      execute format('alter publication supabase_realtime add table %s', target_table);
    end if;
  end loop;
end;
$$;

