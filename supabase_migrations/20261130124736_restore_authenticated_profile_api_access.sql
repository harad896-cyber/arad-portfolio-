-- Restore only the API privileges required by the profile editor and profile bootstrap.
-- RLS remains enabled; existing profiles_insert_own and profiles_update_own policies
-- continue to restrict writes to auth.uid() = id. Do not grant profile writes to anon.
grant select, insert, update on table public.profiles to authenticated;
