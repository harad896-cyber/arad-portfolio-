-- Allow signed-in clients to read and edit profiles while RLS keeps row ownership enforced.
-- Policies profiles_select_authenticated, profiles_insert_own and profiles_update_own
-- remain the authorization boundary for every row.
grant select, insert, update on table public.profiles to authenticated;
