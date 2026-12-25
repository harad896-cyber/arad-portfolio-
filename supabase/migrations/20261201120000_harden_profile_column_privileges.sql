-- GapResan: restore least-privilege access to profile columns.
-- A previous compatibility grant reopened every column after the hardening migration.
begin;

revoke all privileges on table public.profiles from anon, authenticated;

-- پاک‌سازی مجوزهای ستونی قدیمی، از جمله ستون‌های حساس مدیریتی و تماس.
revoke all privileges (
  id, username, display_name, avatar_url, bio, is_online, last_seen,
  created_at, phone, country, is_verified, is_owner, joined_at,
  profile_status, status_emoji, name_emoji
) on table public.profiles from anon, authenticated;

grant select (
  id, username, display_name, avatar_url, bio, is_online, last_seen,
  created_at, is_verified, joined_at, profile_status, status_emoji, name_emoji
) on table public.profiles to authenticated;

grant insert (
  id, username, display_name, avatar_url, bio, is_online, last_seen,
  profile_status, status_emoji, name_emoji
) on table public.profiles to authenticated;

grant update (
  username, display_name, avatar_url, bio, is_online, last_seen,
  profile_status, status_emoji, name_emoji
) on table public.profiles to authenticated;

commit;
