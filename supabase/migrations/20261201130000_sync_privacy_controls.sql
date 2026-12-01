-- GapResan: make privacy controls read the same settings row the app edits.
begin;

alter table public.user_settings
  add column if not exists links_visibility text not null default 'everybody',
  add column if not exists read_receipts_enabled boolean not null default true;

do $$
begin
  if not exists (select 1 from pg_constraint where conname='user_settings_links_visibility_check') then
    alter table public.user_settings add constraint user_settings_links_visibility_check
      check (links_visibility in ('everybody','contacts','nobody'));
  end if;
end $$;

-- این تابع از user_settings می‌خواند؛ همان جدولی که صفحهٔ حریم خصوصی به‌روزرسانی می‌کند.
create or replace function public.can_view_profile_field(p_owner uuid, p_field text)
returns boolean
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare
  v_visibility text;
  v_viewer uuid := auth.uid();
begin
  if v_viewer is null then return false; end if;
  if v_viewer = p_owner then return true; end if;

  select case p_field
    when 'phone_visibility' then phone_visibility
    when 'profile_photo_visibility' then profile_photo_visibility
    when 'last_seen_visibility' then last_seen_visibility
    when 'bio_visibility' then bio_visibility
    when 'links_visibility' then links_visibility
    when 'groups_visibility' then groups_visibility
    when 'calls_visibility' then calls_visibility
    when 'forwards_visibility' then forwards_visibility
    else 'nobody'
  end
  into v_visibility
  from public.user_settings
  where user_id = p_owner;

  v_visibility := coalesce(v_visibility, case
    when p_field in ('profile_photo_visibility','bio_visibility','links_visibility') then 'everybody'
    else 'contacts'
  end);

  return v_visibility = 'everybody'
    or (v_visibility = 'contacts' and public.are_profile_contacts(p_owner, v_viewer));
end;
$$;

revoke all on function public.can_view_profile_field(uuid, text) from public, anon;
grant execute on function public.can_view_profile_field(uuid, text) to authenticated;

-- نگهداری جدول privacy_settings به‌عنوان نسخهٔ سازگار برای سرویس‌های بعدی.
create or replace function public.sync_gapresan_privacy_settings()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if auth.uid() is not null and auth.uid() <> new.user_id then
    raise exception 'not_authorized';
  end if;
  insert into public.privacy_settings (
    user_id, phone_visibility, profile_photo_visibility, last_seen_visibility,
    bio_visibility, links_visibility, groups_visibility, calls_visibility,
    forwards_visibility, read_receipts_enabled, updated_at
  ) values (
    new.user_id,
    coalesce(new.phone_visibility, 'contacts'),
    coalesce(new.profile_photo_visibility, 'everybody'),
    coalesce(new.last_seen_visibility, 'contacts'),
    coalesce(new.bio_visibility, 'everybody'),
    coalesce(new.links_visibility, 'everybody'),
    coalesce(new.groups_visibility, 'everybody'),
    coalesce(new.calls_visibility, 'everybody'),
    coalesce(new.forwards_visibility, 'everybody'),
    coalesce(new.read_receipts_enabled, true),
    now()
  )
  on conflict (user_id) do update set
    phone_visibility = excluded.phone_visibility,
    profile_photo_visibility = excluded.profile_photo_visibility,
    last_seen_visibility = excluded.last_seen_visibility,
    bio_visibility = excluded.bio_visibility,
    links_visibility = excluded.links_visibility,
    groups_visibility = excluded.groups_visibility,
    calls_visibility = excluded.calls_visibility,
    forwards_visibility = excluded.forwards_visibility,
    read_receipts_enabled = excluded.read_receipts_enabled,
    updated_at = now();
  return new;
end;
$$;
revoke all on function public.sync_gapresan_privacy_settings() from public, anon, authenticated;
drop trigger if exists user_settings_sync_gapresan_privacy on public.user_settings;
create trigger user_settings_sync_gapresan_privacy
after insert or update of
  phone_visibility, profile_photo_visibility, last_seen_visibility,
  bio_visibility, links_visibility, groups_visibility, calls_visibility,
  forwards_visibility, read_receipts_enabled
on public.user_settings
for each row execute function public.sync_gapresan_privacy_settings();

-- همگام‌سازی اولیهٔ حساب‌های موجود.
insert into public.privacy_settings (
  user_id, phone_visibility, profile_photo_visibility, last_seen_visibility,
  bio_visibility, links_visibility, groups_visibility, calls_visibility,
  forwards_visibility, read_receipts_enabled
)
select
  user_id, phone_visibility, profile_photo_visibility, last_seen_visibility,
  bio_visibility, links_visibility, groups_visibility, calls_visibility,
  forwards_visibility, read_receipts_enabled
from public.user_settings
on conflict (user_id) do update set
  phone_visibility = excluded.phone_visibility,
  profile_photo_visibility = excluded.profile_photo_visibility,
  last_seen_visibility = excluded.last_seen_visibility,
  bio_visibility = excluded.bio_visibility,
  links_visibility = excluded.links_visibility,
  groups_visibility = excluded.groups_visibility,
  calls_visibility = excluded.calls_visibility,
  forwards_visibility = excluded.forwards_visibility,
  read_receipts_enabled = excluded.read_receipts_enabled,
  updated_at = now();

commit;
