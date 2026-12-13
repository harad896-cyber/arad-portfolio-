-- Keep the existing display_name API compatible while exposing full_name
-- for clients that use the standard profile field name. All changes are additive.
begin;

alter table public.profiles
  add column if not exists full_name text;

update public.profiles
set full_name = coalesce(nullif(btrim(full_name), ''), display_name)
where full_name is null or btrim(full_name) = '';

create or replace function public.sync_profile_name_alias()
returns trigger
language plpgsql
set search_path = pg_catalog, public
as $$
begin
  if tg_op = 'INSERT' then
    if nullif(btrim(new.full_name), '') is null then
      new.full_name := new.display_name;
    else
      new.display_name := btrim(new.full_name);
    end if;
  elsif new.full_name is distinct from old.full_name then
    new.display_name := nullif(btrim(new.full_name), '');
  elsif new.display_name is distinct from old.display_name then
    new.full_name := new.display_name;
  end if;
  return new;
end;
$$;

revoke all on function public.sync_profile_name_alias() from public, anon, authenticated;

drop trigger if exists profiles_sync_name_alias on public.profiles;
create trigger profiles_sync_name_alias
before insert or update of full_name, display_name on public.profiles
for each row execute function public.sync_profile_name_alias();

revoke all privileges (full_name) on table public.profiles from anon, authenticated;
grant select (full_name) on table public.profiles to authenticated;
grant insert (full_name) on table public.profiles to authenticated;
grant update (full_name) on table public.profiles to authenticated;

-- Expand only a legacy 70-character bio constraint if one exists.
do $$
declare item record;
begin
  for item in
    select conname, pg_get_constraintdef(oid) as definition
    from pg_constraint
    where conrelid = 'public.profiles'::regclass
      and contype = 'c'
  loop
    if item.definition ~* 'char_length\\s*\\(\\s*bio\\s*\\)\\s*<=\\s*70' then
      execute format('alter table public.profiles drop constraint %I', item.conname);
    end if;
  end loop;
end;
$$;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.profiles'::regclass
      and conname = 'profiles_bio_length_150_check'
  ) then
    alter table public.profiles
      add constraint profiles_bio_length_150_check
      check (char_length(coalesce(bio, '')) <= 150) not valid;
  end if;
end;
$$;

-- Profile changes must be published so targeted client subscriptions can
-- update chat rows and message sender labels without reloading chat history.
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (
       select 1 from pg_publication_tables
       where pubname = 'supabase_realtime'
         and schemaname = 'public'
         and tablename = 'profiles'
     ) then
    alter publication supabase_realtime add table public.profiles;
  end if;
end;
$$;

commit;
