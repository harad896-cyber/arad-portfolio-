-- GapResan: پایهٔ امن پروفایل، لینک‌ها و حریم خصوصی
-- این مهاجرت فقط ستون‌ها و جدول‌های افزایشی می‌سازد و داده‌های فعلی را حذف نمی‌کند.

begin;

-- وضعیت کوتاه پروفایل و ایموجی کنار نام
alter table public.profiles
  add column if not exists profile_status text not null default '',
  add column if not exists status_emoji text not null default '',
  add column if not exists name_emoji text not null default '';

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'profiles_profile_status_length_check') then
    alter table public.profiles add constraint profiles_profile_status_length_check
      check (char_length(profile_status) <= 70);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'profiles_status_emoji_length_check') then
    alter table public.profiles add constraint profiles_status_emoji_length_check
      check (char_length(status_emoji) <= 16);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'profiles_name_emoji_length_check') then
    alter table public.profiles add constraint profiles_name_emoji_length_check
      check (char_length(name_emoji) <= 16);
  end if;
end $$;

-- سیاست‌های حریم خصوصی از داده‌های عمومی پروفایل جدا هستند.
create table if not exists public.privacy_settings (
  user_id uuid primary key references auth.users(id) on delete cascade,
  phone_visibility text not null default 'contacts',
  profile_photo_visibility text not null default 'everybody',
  last_seen_visibility text not null default 'contacts',
  bio_visibility text not null default 'everybody',
  links_visibility text not null default 'everybody',
  groups_visibility text not null default 'everybody',
  calls_visibility text not null default 'everybody',
  forwards_visibility text not null default 'everybody',
  read_receipts_enabled boolean not null default true,
  updated_at timestamptz not null default now(),
  constraint privacy_phone_visibility_check check (phone_visibility in ('everybody','contacts','nobody')),
  constraint privacy_photo_visibility_check check (profile_photo_visibility in ('everybody','contacts','nobody')),
  constraint privacy_last_seen_visibility_check check (last_seen_visibility in ('everybody','contacts','nobody')),
  constraint privacy_bio_visibility_check check (bio_visibility in ('everybody','contacts','nobody')),
  constraint privacy_links_visibility_check check (links_visibility in ('everybody','contacts','nobody')),
  constraint privacy_groups_visibility_check check (groups_visibility in ('everybody','contacts','nobody')),
  constraint privacy_calls_visibility_check check (calls_visibility in ('everybody','contacts','nobody')),
  constraint privacy_forwards_visibility_check check (forwards_visibility in ('everybody','contacts','nobody'))
);
-- انتقال تنظیمات حریم خصوصی قبلی بدون حذف یا بازنویسی داده‌ها.
insert into public.privacy_settings (
  user_id, phone_visibility, profile_photo_visibility, last_seen_visibility,
  bio_visibility, groups_visibility, calls_visibility, forwards_visibility
)
select
  user_id, phone_visibility, profile_photo_visibility, last_seen_visibility,
  bio_visibility, groups_visibility, calls_visibility, forwards_visibility
from public.user_settings
on conflict (user_id) do nothing;

alter table public.privacy_settings enable row level security;
drop policy if exists privacy_settings_select_own on public.privacy_settings;
create policy privacy_settings_select_own on public.privacy_settings
  for select to authenticated using ((select auth.uid()) = user_id);
drop policy if exists privacy_settings_insert_own on public.privacy_settings;
create policy privacy_settings_insert_own on public.privacy_settings
  for insert to authenticated with check ((select auth.uid()) = user_id);
drop policy if exists privacy_settings_update_own on public.privacy_settings;
create policy privacy_settings_update_own on public.privacy_settings
  for update to authenticated using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
grant select, insert, update on public.privacy_settings to authenticated;
revoke all on public.privacy_settings from anon;

-- لینک‌های شخصی؛ فقط http و https و حداکثر پنج لینک برای هر حساب.
create table if not exists public.profile_links (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  label text not null,
  url text not null,
  sort_order smallint not null default 0,
  created_at timestamptz not null default now(),
  constraint profile_links_label_length_check check (char_length(trim(label)) between 1 and 40),
  constraint profile_links_url_length_check check (char_length(url) between 8 and 2048),
  constraint profile_links_http_url_check check (url ~* '^https?://[^[:space:]]+$'),
  constraint profile_links_sort_order_check check (sort_order between 0 and 4)
);
create index if not exists profile_links_user_sort_idx on public.profile_links(user_id, sort_order, created_at);
create or replace function public.enforce_profile_links_limit()
returns trigger language plpgsql security definer
set search_path = pg_catalog, public
as $$
declare v_count integer;
begin
  if auth.uid() is distinct from new.user_id then
    raise exception 'not_authorized';
  end if;
  select count(*) into v_count from public.profile_links
    where user_id = new.user_id and id is distinct from new.id;
  if v_count >= 5 then raise exception 'profile_link_limit_exceeded'; end if;
  new.label := trim(new.label);
  new.url := trim(new.url);
  if new.url !~* '^https?://[^[:space:]]+$' then raise exception 'invalid_profile_link_url'; end if;
  return new;
end $$;
revoke all on function public.enforce_profile_links_limit() from public, anon, authenticated;
drop trigger if exists profile_links_validate_before_write on public.profile_links;
create trigger profile_links_validate_before_write
before insert or update on public.profile_links
for each row execute function public.enforce_profile_links_limit();
alter table public.profile_links enable row level security;
drop policy if exists profile_links_insert_own on public.profile_links;
create policy profile_links_insert_own on public.profile_links
  for insert to authenticated with check ((select auth.uid()) = user_id);
drop policy if exists profile_links_update_own on public.profile_links;
create policy profile_links_update_own on public.profile_links
  for update to authenticated using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
drop policy if exists profile_links_delete_own on public.profile_links;
create policy profile_links_delete_own on public.profile_links
  for delete to authenticated using ((select auth.uid()) = user_id);
grant select, insert, update, delete on public.profile_links to authenticated;
revoke all on public.profile_links from anon;

-- آلبوم عکس پروفایل، بدون ذخیرهٔ فایل در جدول.
create table if not exists public.profile_photos (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  storage_path text not null unique,
  created_at timestamptz not null default now(),
  is_current boolean not null default false,
  constraint profile_photos_owner_path_check check (storage_path like user_id::text || '/%')
);
create index if not exists profile_photos_user_created_idx on public.profile_photos(user_id, created_at desc);
create unique index if not exists profile_photos_one_current_idx on public.profile_photos(user_id) where is_current;
alter table public.profile_photos enable row level security;
drop policy if exists profile_photos_select_own on public.profile_photos;
create policy profile_photos_select_own on public.profile_photos
  for select to authenticated using ((select auth.uid()) = user_id);
drop policy if exists profile_photos_insert_own on public.profile_photos;
create policy profile_photos_insert_own on public.profile_photos
  for insert to authenticated with check ((select auth.uid()) = user_id and storage_path like user_id::text || '/%');
drop policy if exists profile_photos_update_own on public.profile_photos;
create policy profile_photos_update_own on public.profile_photos
  for update to authenticated using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id and storage_path like user_id::text || '/%');
drop policy if exists profile_photos_delete_own on public.profile_photos;
create policy profile_photos_delete_own on public.profile_photos
  for delete to authenticated using ((select auth.uid()) = user_id);
grant select, insert, update, delete on public.profile_photos to authenticated;
revoke all on public.profile_photos from anon;

-- تشخیص مخاطب بر پایهٔ عضویت مشترک در گفتگوی مستقیم موجود؛
-- از جدول یا رابطهٔ حدسیِ مخاطبین استفاده نمی‌کنیم.
create or replace function public.are_profile_contacts(p_owner uuid, p_viewer uuid)
returns boolean language sql stable security definer
set search_path = pg_catalog, public
as $$
  select exists (
    select 1
    from public.conversation_members a
    join public.conversation_members b on b.conversation_id = a.conversation_id
    join public.conversations c on c.id = a.conversation_id
    where a.user_id = p_owner and b.user_id = p_viewer
      and c.type = 'direct'
  );
$$;
revoke all on function public.are_profile_contacts(uuid, uuid) from public, anon;
grant execute on function public.are_profile_contacts(uuid, uuid) to authenticated;

create or replace function public.can_view_profile_field(p_owner uuid, p_field text)
returns boolean language plpgsql stable security definer
set search_path = pg_catalog, public
as $$
declare v_visibility text; v_viewer uuid := auth.uid();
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
  end into v_visibility
  from public.privacy_settings where user_id = p_owner;
  v_visibility := coalesce(v_visibility, case
    when p_field = 'profile_photo_visibility' or p_field = 'bio_visibility' or p_field = 'links_visibility' then 'everybody'
    else 'contacts'
  end);
  return v_visibility = 'everybody'
    or (v_visibility = 'contacts' and public.are_profile_contacts(p_owner, v_viewer));
end;
$$;
revoke all on function public.can_view_profile_field(uuid, text) from public, anon;
grant execute on function public.can_view_profile_field(uuid, text) to authenticated;

-- خواندن لینک‌ها فقط برای صاحب پروفایل یا افراد مجاز است.
drop policy if exists profile_links_select_visible on public.profile_links;
create policy profile_links_select_visible on public.profile_links
  for select to authenticated using (
    user_id = (select auth.uid())
    or public.can_view_profile_field(user_id, 'links_visibility')
  );

-- تنظیمات ظاهری/ایموجی به user_settings فعلی اضافه می‌شوند.
-- ستون theme_mode از قبل با محدودیت dark/light وجود دارد؛ حالت خودکار را امن اضافه می‌کنیم.
alter table public.user_settings drop constraint if exists user_settings_theme_mode_check;

alter table public.user_settings
  add column if not exists large_emoji_enabled boolean not null default true,
  add column if not exists quick_reactions jsonb not null default '["👍","❤️","😂","😮","😢","🙏"]'::jsonb,
  add column if not exists recent_emojis jsonb not null default '[]'::jsonb,
  add column if not exists theme_mode text not null default 'auto',
  add column if not exists text_scale numeric(3,2) not null default 1.00,
  add column if not exists calendar_type text not null default 'jalali',
  add column if not exists auto_download_wifi boolean not null default true,
  add column if not exists auto_download_mobile boolean not null default false,
  add column if not exists message_preview_enabled boolean not null default true,
  add column if not exists notification_sound_enabled boolean not null default true;
do $$
begin
  if not exists (select 1 from pg_constraint where conname='user_settings_theme_mode_full_check') then
    alter table public.user_settings add constraint user_settings_theme_mode_full_check
      check (theme_mode in ('auto','dark','light'));
  end if;
  if not exists (select 1 from pg_constraint where conname='user_settings_text_scale_check') then
    alter table public.user_settings add constraint user_settings_text_scale_check
      check (text_scale between 0.85 and 1.35);
  end if;
  if not exists (select 1 from pg_constraint where conname='user_settings_calendar_type_check') then
    alter table public.user_settings add constraint user_settings_calendar_type_check
      check (calendar_type in ('jalali','gregorian'));
  end if;
  if not exists (select 1 from pg_constraint where conname='user_settings_quick_reactions_check') then
    alter table public.user_settings add constraint user_settings_quick_reactions_check
      check (jsonb_typeof(quick_reactions) = 'array' and jsonb_array_length(quick_reactions) = 6);
  end if;
end $$;

-- دسترسی فقط به فیلدهای جدید؛ ستون‌های حساس پروفایل همچنان بسته می‌مانند.
grant select (profile_status, status_emoji, name_emoji) on public.profiles to authenticated;
grant update (profile_status, status_emoji, name_emoji) on public.profiles to authenticated;

-- ساخت پروفایل حداقلی بعد از ثبت‌نام؛ upsert فقط در نبود ردیف اثر می‌گذارد.
create or replace function public.bootstrap_gapresan_profile()
returns trigger language plpgsql security definer
set search_path = pg_catalog, public
as $$
begin
  insert into public.profiles(id, display_name)
  values (
    new.id,
    coalesce(nullif(trim(new.raw_user_meta_data->>'full_name'), ''),
             nullif(split_part(coalesce(new.email, ''), '@', 1), ''),
             'کاربر')
  )
  on conflict (id) do nothing;
  insert into public.privacy_settings(user_id) values (new.id)
  on conflict (user_id) do nothing;
  return new;
end $$;
revoke all on function public.bootstrap_gapresan_profile() from public, anon, authenticated;
drop trigger if exists on_auth_user_created_gapresan_profile on auth.users;
create trigger on_auth_user_created_gapresan_profile
after insert on auth.users
for each row execute function public.bootstrap_gapresan_profile();

-- Bucket خصوصی تا تنظیم نمایش عکس واقعاً قابل اعمال باشد.
insert into storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
values ('avatars', 'avatars', false, 5242880, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set
  public = false,
  file_size_limit = 5242880,
  allowed_mime_types = array['image/jpeg','image/png','image/webp'];

drop policy if exists avatars_read_by_profile_privacy on storage.objects;
create policy avatars_read_by_profile_privacy on storage.objects
  for select to authenticated using (
    bucket_id = 'avatars'
    and (storage.foldername(name))[1] is not null
    and (
      (storage.foldername(name))[1] = (select auth.uid())::text
      or (
        (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}
  );
drop policy if exists avatars_insert_own_folder on storage.objects;
create policy avatars_insert_own_folder on storage.objects
  for insert to authenticated with check (
    bucket_id = 'avatars'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );
drop policy if exists avatars_update_own_folder on storage.objects;
create policy avatars_update_own_folder on storage.objects
  for update to authenticated using (
    bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text
  ) with check (
    bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text
  );
drop policy if exists avatars_delete_own_folder on storage.objects;
create policy avatars_delete_own_folder on storage.objects
  for delete to authenticated using (
    bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text
  );

commit;

        and public.can_view_profile_field(((storage.foldername(name))[1])::uuid, 'profile_photo_visibility')
      )
    )
  );
drop policy if exists avatars_insert_own_folder on storage.objects;
create policy avatars_insert_own_folder on storage.objects
  for insert to authenticated with check (
    bucket_id = 'avatars'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );
drop policy if exists avatars_update_own_folder on storage.objects;
create policy avatars_update_own_folder on storage.objects
  for update to authenticated using (
    bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text
  ) with check (
    bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text
  );
drop policy if exists avatars_delete_own_folder on storage.objects;
create policy avatars_delete_own_folder on storage.objects
  for delete to authenticated using (
    bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text
  );

commit;
