-- Restore least-privilege profile access after the compatibility grant.
-- Row-level policies still scope writes to auth.uid(); column grants prevent
-- clients from changing ownership, verification, or private contact fields.
begin;

revoke all privileges on table public.profiles from public, anon, authenticated;
revoke all privileges (
  id, username, display_name, full_name, avatar_url, bio,
  is_online, last_seen, created_at, phone, country,
  is_verified, is_owner, joined_at, profile_status, status_emoji, name_emoji
) on table public.profiles from public, anon, authenticated;

grant select (
  id, username, display_name, full_name, avatar_url, bio,
  is_online, last_seen, created_at, is_verified, joined_at,
  profile_status, status_emoji, name_emoji
) on public.profiles to authenticated;

grant insert (
  id, username, display_name, full_name, avatar_url, bio,
  is_online, last_seen, profile_status, status_emoji, name_emoji
) on public.profiles to authenticated;

grant update (
  username, display_name, full_name, avatar_url, bio,
  is_online, last_seen, profile_status, status_emoji, name_emoji
) on public.profiles to authenticated;

commit;
