-- اعتبارسنجی نام کاربری و محدودسازی درخواست‌های حساس در سمت سرور.
begin;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.profiles'::regclass
      and conname = 'profiles_username_format_check'
  ) then
    alter table public.profiles
      add constraint profiles_username_format_check
      check (username is null or username = '' or username ~ '^[a-z0-9_]{5,32}$');
  end if;
end $$;

create table if not exists public.username_change_events (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);
create index if not exists username_change_events_user_time_idx
  on public.username_change_events(user_id, created_at desc);
alter table public.username_change_events enable row level security;
revoke all on public.username_change_events from anon, authenticated;

create or replace function public.enforce_profile_username_rate_limit()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare v_recent integer;
begin
  if new.username is not distinct from old.username then
    return new;
  end if;
  if auth.uid() is not null and auth.uid() <> new.id then
    raise exception 'not_authorized';
  end if;
  if new.username is not null and new.username <> '' then
    new.username := lower(trim(new.username));
    if new.username !~ '^[a-z0-9_]{5,32}$' then
      raise exception 'invalid_username_format';
    end if;
  end if;
  select count(*) into v_recent
  from public.username_change_events
  where user_id = new.id and created_at > now() - interval '24 hours';
  if v_recent >= 5 then
    raise exception 'username_change_rate_limited';
  end if;
  insert into public.username_change_events(user_id) values (new.id);
  return new;
end $$;
revoke all on function public.enforce_profile_username_rate_limit() from public, anon, authenticated;
drop trigger if exists profiles_username_rate_limit_before_update on public.profiles;
create trigger profiles_username_rate_limit_before_update
before update of username on public.profiles
for each row execute function public.enforce_profile_username_rate_limit();

create table if not exists public.avatar_upload_events (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);
create index if not exists avatar_upload_events_user_time_idx
  on public.avatar_upload_events(user_id, created_at desc);
alter table public.avatar_upload_events enable row level security;
revoke all on public.avatar_upload_events from anon, authenticated;

create or replace function public.enforce_avatar_upload_rate_limit()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, storage
as $$
declare
  v_folder text;
  v_user_id uuid;
  v_recent integer;
begin
  if new.bucket_id <> 'avatars' then return new; end if;
  v_folder := (storage.foldername(new.name))[1];
  -- آواتار گروه و کانال مسیر جدا دارد و محدودیت شخصی روی آن اعمال نمی‌شود.
  if v_folder in ('channels', 'groups') then return new; end if;
  if v_folder is null or v_folder !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    raise exception 'invalid_avatar_storage_path';
  end if;
  v_user_id := v_folder::uuid;
  if auth.uid() is not null and auth.uid() <> v_user_id then
    raise exception 'not_authorized';
  end if;
  select count(*) into v_recent
  from public.avatar_upload_events
  where user_id = v_user_id and created_at > now() - interval '1 hour';
  if v_recent >= 8 then
    raise exception 'avatar_upload_rate_limited';
  end if;
  insert into public.avatar_upload_events(user_id) values (v_user_id);
  return new;
end $$;
revoke all on function public.enforce_avatar_upload_rate_limit() from public, anon, authenticated;
drop trigger if exists avatars_upload_rate_limit_before_insert on storage.objects;
create trigger avatars_upload_rate_limit_before_write
before insert or update on storage.objects
for each row execute function public.enforce_avatar_upload_rate_limit();

commit;
