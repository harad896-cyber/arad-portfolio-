begin;

alter table public.group_custom_settings
  add column if not exists visibility text not null default 'private',
  add column if not exists slow_mode_seconds integer not null default 0,
  add column if not exists welcome_message text not null default '',
  add column if not exists rules text not null default '',
  add column if not exists anonymous_admins_enabled boolean not null default false,
  add column if not exists group_tag text,
  add column if not exists theme_key text not null default 'default',
  add column if not exists updated_at timestamptz not null default now(),
  add column if not exists updated_by uuid;

create unique index if not exists group_custom_settings_conversation_id_uidx
  on public.group_custom_settings(conversation_id);

alter table public.group_custom_settings
  drop constraint if exists group_custom_settings_theme_key_check;
alter table public.group_custom_settings
  add constraint group_custom_settings_theme_key_check
  check (theme_key ~ '^[a-z0-9_-]{1,32}$');

insert into public.group_custom_settings(conversation_id)
select id from public.conversations where type='group'
on conflict (conversation_id) do nothing;

create or replace function private.ensure_group_custom_settings_row()
returns trigger language plpgsql security definer
set search_path='public','private'
as $function$
begin
  if new.type='group' then
    insert into public.group_custom_settings(conversation_id)
    values(new.id) on conflict (conversation_id) do nothing;
  end if;
  return new;
end;
$function$;

drop trigger if exists ensure_group_custom_settings_after_insert on public.conversations;
create trigger ensure_group_custom_settings_after_insert
after insert on public.conversations
for each row execute function private.ensure_group_custom_settings_row();

alter table public.group_custom_settings enable row level security;
drop policy if exists group_custom_settings_select_member on public.group_custom_settings;
create policy group_custom_settings_select_member
on public.group_custom_settings for select to authenticated
using (public.conversation_actor_role(conversation_id,(select auth.uid())) is not null);
grant select on public.group_custom_settings to authenticated;

-- Null means unchanged. Explicit false, zero, and empty strings are preserved.
create or replace function public.update_group_custom_settings(
  p_conversation_id uuid,
  p_visibility text default null,
  p_slow_mode_seconds integer default null,
  p_welcome_message text default null,
  p_rules text default null,
  p_anonymous_admins_enabled boolean default null,
  p_group_tag text default null,
  p_theme_key text default null
) returns jsonb
language plpgsql security definer set search_path=''
as $function$
declare
  v_role text;
  v_before public.group_custom_settings%rowtype;
  v_after public.group_custom_settings%rowtype;
  v_tag text;
begin
  if auth.uid() is null then
    raise exception using errcode='42501',message='not_authenticated';
  end if;
  if not exists(select 1 from public.conversations c where c.id=p_conversation_id and c.type='group') then
    raise exception using errcode='22023',message='not_group';
  end if;
  v_role:=public.conversation_actor_role(p_conversation_id,auth.uid());
  if v_role not in ('owner','admin') then
    raise exception using errcode='42501',message='group_settings_owner_admin_only';
  end if;

  insert into public.group_custom_settings(conversation_id)
  values(p_conversation_id) on conflict (conversation_id) do nothing;
  select * into v_before from public.group_custom_settings
  where conversation_id=p_conversation_id for update;

  if p_visibility is not null and p_visibility not in ('private','public','discoverable') then
    raise exception using errcode='22023',message='invalid_group_visibility';
  end if;
  if p_slow_mode_seconds is not null and p_slow_mode_seconds not in (0,5,10,15,30,60,120,300,600) then
    raise exception using errcode='22023',message='invalid_slow_mode_seconds';
  end if;
  if p_welcome_message is not null and char_length(p_welcome_message)>500 then
    raise exception using errcode='22023',message='welcome_message_too_long';
  end if;
  if p_rules is not null and char_length(p_rules)>4000 then
    raise exception using errcode='22023',message='group_rules_too_long';
  end if;
  if p_group_tag is not null and char_length(trim(p_group_tag))>32 then
    raise exception using errcode='22023',message='group_tag_too_long';
  end if;
  v_tag:=case when p_group_tag is null then v_before.group_tag
    else nullif(left(trim(p_group_tag),32),'') end;
  if p_theme_key is not null and p_theme_key !~ '^[a-z0-9_-]{1,32}$' then
    raise exception using errcode='22023',message='invalid_group_theme';
  end if;

  update public.group_custom_settings
  set visibility=coalesce(p_visibility,v_before.visibility),
      slow_mode_seconds=coalesce(p_slow_mode_seconds,v_before.slow_mode_seconds),
      welcome_message=coalesce(p_welcome_message,v_before.welcome_message),
      rules=coalesce(p_rules,v_before.rules),
      anonymous_admins_enabled=coalesce(p_anonymous_admins_enabled,v_before.anonymous_admins_enabled),
      group_tag=v_tag,
      theme_key=coalesce(p_theme_key,v_before.theme_key),
      updated_at=now(),updated_by=auth.uid()
  where conversation_id=p_conversation_id
  returning * into v_after;

  if p_visibility is not null then
    update public.conversations
    set is_public=(p_visibility<>'private'),join_approval=(p_visibility='discoverable')
    where id=p_conversation_id and type='group';
  end if;

  if to_jsonb(v_before)-'updated_at'-'updated_by'
     is distinct from to_jsonb(v_after)-'updated_at'-'updated_by' then
    insert into public.group_audit_logs(conversation_id,actor_id,action,details)
    values(p_conversation_id,auth.uid(),'group_custom_settings_updated',
      jsonb_build_object('visibility',v_after.visibility,
        'slow_mode_seconds',v_after.slow_mode_seconds,
        'welcome_message_changed',v_after.welcome_message is distinct from v_before.welcome_message,
        'rules_changed',v_after.rules is distinct from v_before.rules,
        'anonymous_admins_enabled',v_after.anonymous_admins_enabled,
        'group_tag',v_after.group_tag,'theme_key',v_after.theme_key));
  end if;
  return to_jsonb(v_after);
end;
$function$;

revoke all on function public.update_group_custom_settings(uuid,text,integer,text,text,boolean,text,text) from public,anon;
grant execute on function public.update_group_custom_settings(uuid,text,integer,text,text,boolean,text,text) to authenticated;

do $publication$
begin
  if exists(select 1 from pg_publication where pubname='supabase_realtime')
     and not exists(select 1 from pg_publication_tables where pubname='supabase_realtime'
       and schemaname='public' and tablename='group_custom_settings') then
    alter publication supabase_realtime add table public.group_custom_settings;
  end if;
end;
$publication$;

alter table public.profiles enable row level security;
drop policy if exists profiles_update_own on public.profiles;
create policy profiles_update_own on public.profiles for update to authenticated
using ((select auth.uid())=id) with check ((select auth.uid())=id);
drop policy if exists profiles_insert_own on public.profiles;
create policy profiles_insert_own on public.profiles for insert to authenticated
with check ((select auth.uid())=id);
grant select (id,username,display_name,full_name,avatar_url,bio,is_online,last_seen,profile_status,status_emoji,name_emoji)
on public.profiles to authenticated;
grant insert (id,username,display_name,full_name,avatar_url,bio,profile_status,status_emoji,name_emoji)
on public.profiles to authenticated;
grant update (username,display_name,full_name,avatar_url,bio,is_online,last_seen,profile_status,status_emoji,name_emoji)
on public.profiles to authenticated;

commit;
