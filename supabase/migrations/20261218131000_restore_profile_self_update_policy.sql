-- Restore a narrowly scoped self-update path for the profile editor.
begin;
alter table public.profiles enable row level security;

drop policy if exists profiles_update_own on public.profiles;
create policy profiles_update_own
on public.profiles
for update to authenticated
using ((select auth.uid()) = id)
with check ((select auth.uid()) = id);

drop policy if exists profiles_insert_own on public.profiles;
create policy profiles_insert_own
on public.profiles
for insert to authenticated
with check ((select auth.uid()) = id);

grant select (id,username,display_name,avatar_url,bio,is_online,last_seen,profile_status,status_emoji,name_emoji)
on public.profiles to authenticated;
grant insert (id,username,display_name,avatar_url,bio,profile_status,status_emoji,name_emoji)
on public.profiles to authenticated;
grant update (username,display_name,avatar_url,bio,is_online,last_seen,profile_status,status_emoji,name_emoji)
on public.profiles to authenticated;
commit;
