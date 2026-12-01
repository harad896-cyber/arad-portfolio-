
-- GapResan group/channel permission model and server-side enforcement.
do $$ begin create type public.conversation_actor_scope as enum ('all_members','admins_only','owner_only'); exception when duplicate_object then null; end $$;
do $$ begin create type public.conversation_role_v2 as enum ('owner','admin','moderator','member'); exception when duplicate_object then null; end $$;
do $$ begin create type public.conversation_permission_v2 as enum ('SEND_MESSAGE','SEND_MEDIA','ADD_MEMBER','CREATE_INVITE_LINK','REVOKE_INVITE_LINK','PIN_MESSAGE','DELETE_ANY_MESSAGE','EDIT_GROUP_INFO','MANAGE_ADMINS','MUTE_MEMBER','BAN_MEMBER','VIEW_MEMBERS','REACT','COMMENT'); exception when duplicate_object then null; end $$;

create table if not exists public.conversation_settings (
 conversation_id uuid primary key references public.conversations(id) on delete cascade,
 who_can_add_members public.conversation_actor_scope not null default 'admins_only',
 who_can_create_invite_link public.conversation_actor_scope not null default 'admins_only',
 who_can_send_messages public.conversation_actor_scope not null default 'all_members',
 who_can_pin public.conversation_actor_scope not null default 'admins_only',
 who_can_edit_info public.conversation_actor_scope not null default 'admins_only',
 allow_reactions boolean not null default true,
 who_can_react public.conversation_actor_scope not null default 'all_members',
 comments_enabled boolean not null default false,
 who_can_comment public.conversation_actor_scope not null default 'all_members',
 updated_by uuid references auth.users(id) on delete set null,
 updated_at timestamptz not null default now()
);
create table if not exists public.conversation_permission_overrides (
 conversation_id uuid not null references public.conversations(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 permission public.conversation_permission_v2 not null,
 allowed boolean not null,
 updated_by uuid references auth.users(id) on delete set null,
 updated_at timestamptz not null default now(),
 primary key(conversation_id,user_id,permission)
);
create table if not exists public.conversation_action_limits (
 actor_id uuid not null references auth.users(id) on delete cascade,
 conversation_id uuid not null references public.conversations(id) on delete cascade,
 action text not null,
 window_started_at timestamptz not null default now(),
 hit_count integer not null default 0,
 primary key(actor_id,conversation_id,action)
);
create table if not exists public.channel_post_comments (
 id uuid primary key default gen_random_uuid(),
 conversation_id uuid not null references public.conversations(id) on delete cascade,
 post_id uuid not null references public.messages(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 body text not null check(length(trim(body)) between 1 and 4000),
 created_at timestamptz not null default now(),
 edited_at timestamptz,
 deleted_at timestamptz
);
create index if not exists channel_post_comments_post_idx on public.channel_post_comments(conversation_id,post_id,created_at);

alter table public.conversation_role_permissions drop constraint if exists conversation_role_permissions_permission_key_check;
alter table public.conversation_role_permissions add constraint conversation_role_permissions_permission_key_check
 check(permission_key in ('send_messages','send_media','add_members','remove_members','create_invite_link','revoke_invite_link','pin_messages','delete_messages','edit_group_info','mention_all','mute_members','ban_members','approve_join','view_members','react','comment'));
alter table public.conversation_members drop constraint if exists conversation_members_role_check;
alter table public.conversation_members add constraint conversation_members_role_check check(role in ('member','admin','moderator','subscriber'));

alter table public.conversation_settings enable row level security;
alter table public.conversation_role_permissions enable row level security;
alter table public.conversation_permission_overrides enable row level security;
alter table public.conversation_action_limits enable row level security;
alter table public.channel_post_comments enable row level security;
revoke all on public.conversation_role_permissions,public.conversation_permission_overrides,public.conversation_action_limits from anon,authenticated;
drop policy if exists conversation_settings_member_read on public.conversation_settings;
create policy conversation_settings_member_read on public.conversation_settings for select to authenticated using (
 exists(select 1 from public.conversation_members m where m.conversation_id=conversation_settings.conversation_id and m.user_id=(select auth.uid()))
 or exists(select 1 from public.conversations c where c.id=conversation_settings.conversation_id and c.created_by=(select auth.uid()))
);
grant select on public.conversation_settings to authenticated;

create or replace function private.consume_conversation_rate_limit(p_conversation_id uuid,p_action text,p_limit integer,p_window_seconds integer)
returns void language plpgsql security definer set search_path=public,private
as $$
declare v_count integer; v_uid uuid:=auth.uid();
begin
 if v_uid is null then raise exception using errcode='42501',message='not_authenticated'; end if;
 if p_limit<1 or p_window_seconds<1 then raise exception 'invalid_rate_limit'; end if;
 insert into public.conversation_action_limits(actor_id,conversation_id,action,window_started_at,hit_count)
 values(v_uid,p_conversation_id,p_action,now(),1)
 on conflict(actor_id,conversation_id,action) do update set
  window_started_at=case when conversation_action_limits.window_started_at<=now()-make_interval(secs=>p_window_seconds) then now() else conversation_action_limits.window_started_at end,
  hit_count=case when conversation_action_limits.window_started_at<=now()-make_interval(secs=>p_window_seconds) then 1 else conversation_action_limits.hit_count+1 end
 returning hit_count into v_count;
 if v_count>p_limit then raise exception using errcode='42901',message='rate_limit_exceeded'; end if;
end; $$;

create or replace function private.ensure_conversation_settings()
returns trigger language plpgsql security definer set search_path=public,private
as $$
begin
 if new.type in ('group','channel') then
  insert into public.conversation_settings(conversation_id,who_can_add_members,who_can_create_invite_link,who_can_send_messages,who_can_pin,who_can_edit_info,allow_reactions,who_can_react,comments_enabled,who_can_comment)
  values(new.id,'admins_only','admins_only',case when new.type='channel' then 'admins_only'::public.conversation_actor_scope else 'all_members'::public.conversation_actor_scope end,
   'admins_only','admins_only',coalesce(new.allow_reactions,true),'all_members',false,'all_members')
  on conflict(conversation_id) do nothing;
 end if;
 return new;
end; $$;
drop trigger if exists ensure_conversation_settings_after_insert on public.conversations;
create trigger ensure_conversation_settings_after_insert after insert on public.conversations for each row execute function private.ensure_conversation_settings();
insert into public.conversation_settings(conversation_id,who_can_add_members,who_can_create_invite_link,who_can_send_messages,who_can_pin,who_can_edit_info,allow_reactions,who_can_react,comments_enabled,who_can_comment)
select c.id,'admins_only','admins_only',case when c.type='channel' then 'admins_only'::public.conversation_actor_scope else 'all_members'::public.conversation_actor_scope end,
 'admins_only','admins_only',coalesce(c.allow_reactions,true),'all_members',false,'all_members'
from public.conversations c where c.type in ('group','channel') on conflict(conversation_id) do nothing;
update public.conversation_settings set who_can_send_messages='all_members' where conversation_id in (select id from public.conversations where type='group');
update public.conversations set only_admins_can_post=false where type='group';
drop trigger if exists trg_conversation_invite_code on public.conversations;
update public.conversations set invite_code=null where type in ('group','channel');

create or replace function public.conversation_actor_role(p_conversation_id uuid,p_user_id uuid default auth.uid())
returns text language plpgsql stable security definer set search_path=''
as $$
declare v_type text; v_owner uuid; v_role text;
begin
 if p_user_id is null then return null; end if;
 select c.type,c.created_by into v_type,v_owner from public.conversations c where c.id=p_conversation_id;
 if not found or v_type not in ('group','channel') then return null; end if;
 if v_owner=p_user_id then return 'owner'; end if;
 if exists(select 1 from public.group_banned_members b where b.conversation_id=p_conversation_id and b.user_id=p_user_id) then return null; end if;
 select a.role into v_role from public.conversation_admins a where a.conversation_id=p_conversation_id and a.user_id=p_user_id limit 1;
 if v_role in ('owner','admin','moderator') then return v_role; end if;
 select m.role into v_role from public.conversation_members m where m.conversation_id=p_conversation_id and m.user_id=p_user_id limit 1;
 if v_type='channel' and v_role in ('member','subscriber') then return 'subscriber'; end if;
 if v_role in ('admin','owner','moderator','member','subscriber') then return v_role; end if;
 return null;
end; $$;

create or replace function private.default_role_permission(p_type text,p_role text,p_permission text,p_settings public.conversation_settings)
returns boolean language plpgsql immutable
as $$
begin
 if p_role='owner' then return true; end if;
 if p_type='channel' then
  if p_permission in ('send_messages','send_media','add_members','remove_members','create_invite_link','revoke_invite_link','pin_messages','delete_messages','edit_group_info','mute_members','ban_members','approve_join') then return p_role='admin'; end if;
  if p_permission='view_members' then return p_role in ('admin','moderator','subscriber'); end if;
  if p_permission='react' then return p_settings.allow_reactions and (p_settings.who_can_react='all_members' or p_role='admin'); end if;
  if p_permission='comment' then return p_settings.comments_enabled and (p_settings.who_can_comment='all_members' or p_role='admin'); end if;
  return false;
 end if;
 if p_type='group' then
  if p_permission in ('send_messages','send_media') then return p_settings.who_can_send_messages='all_members' or p_role in ('admin','owner'); end if;
  if p_permission='add_members' then return p_settings.who_can_add_members='all_members' or p_role in ('admin','owner'); end if;
  if p_permission='create_invite_link' then return p_settings.who_can_create_invite_link='all_members' or p_role in ('admin','owner'); end if;
  if p_permission='pin_messages' then return p_settings.who_can_pin='all_members' or p_role in ('admin','owner'); end if;
  if p_permission='edit_group_info' then return p_settings.who_can_edit_info='all_members' or p_role in ('admin','owner'); end if;
  if p_permission='view_members' then return true; end if;
  if p_permission='react' then return p_settings.allow_reactions; end if;
  if p_permission='delete_messages' then return p_role in ('admin','owner'); end if;
  if p_permission in ('remove_members','ban_members','mute_members','revoke_invite_link','approve_join') then return p_role in ('admin','owner'); end if;
  if p_permission='mention_all' then return p_role in ('admin','owner','moderator'); end if;
 end if;
 return false;
end; $$;

create or replace function private.has_conversation_permission(p_conversation_id uuid,p_permission public.conversation_permission_v2,p_user_id uuid default auth.uid())
returns boolean language plpgsql stable security definer set search_path=public,private
as $$
declare v_type text; v_role text; v_settings public.conversation_settings%rowtype; v_key text; v_allowed boolean;
begin
 if p_user_id is null then return false; end if;
 select c.type into v_type from public.conversations c where c.id=p_conversation_id;
 v_role:=public.conversation_actor_role(p_conversation_id,p_user_id);
 if v_type not in ('group','channel') or v_role is null then return false; end if;
 if p_permission='MANAGE_ADMINS' then return v_role='owner'; end if;
 select * into v_settings from public.conversation_settings where conversation_id=p_conversation_id;
 if not found then return false; end if;
 v_key:=case p_permission
  when 'SEND_MESSAGE' then 'send_messages' when 'SEND_MEDIA' then 'send_media'
  when 'ADD_MEMBER' then 'add_members' when 'CREATE_INVITE_LINK' then 'create_invite_link'
  when 'REVOKE_INVITE_LINK' then 'revoke_invite_link' when 'PIN_MESSAGE' then 'pin_messages'
  when 'DELETE_ANY_MESSAGE' then 'delete_messages' when 'EDIT_GROUP_INFO' then 'edit_group_info'
  when 'MUTE_MEMBER' then 'mute_members' when 'BAN_MEMBER' then 'ban_members'
  when 'VIEW_MEMBERS' then 'view_members' when 'REACT' then 'react' when 'COMMENT' then 'comment'
  else null end;
 if v_key is null then return false; end if;
 if v_type='channel' and p_permission in ('SEND_MESSAGE','SEND_MEDIA','ADD_MEMBER','CREATE_INVITE_LINK','REVOKE_INVITE_LINK','PIN_MESSAGE','DELETE_ANY_MESSAGE','EDIT_GROUP_INFO','MUTE_MEMBER','BAN_MEMBER') then return v_role in ('owner','admin'); end if;
 if p_permission='DELETE_ANY_MESSAGE' then return v_role in ('owner','admin'); end if;
 if p_permission='VIEW_MEMBERS' then return true; end if;
 if p_permission='REACT' then
  if not coalesce(v_settings.allow_reactions,true) then return false; end if;
  if v_settings.who_can_react='admins_only' and v_role not in ('owner','admin') then return false; end if;
 end if;
 if p_permission='COMMENT' then
  if v_type<>'channel' or not coalesce(v_settings.comments_enabled,false) then return false; end if;
  if v_settings.who_can_comment='admins_only' and v_role not in ('owner','admin') then return false; end if;
 end if;
 select o.allowed into v_allowed from public.conversation_permission_overrides o
 where o.conversation_id=p_conversation_id and o.user_id=p_user_id and o.permission=p_permission;
 if found then return v_allowed; end if;
 select rp.enabled into v_allowed from public.conversation_role_permissions rp
 where rp.conversation_id=p_conversation_id and rp.role=v_role and rp.permission_key=v_key;
 if found then
  if v_type='group' and p_permission='ADD_MEMBER' and v_settings.who_can_add_members='admins_only' and v_role not in ('owner','admin') then return false; end if;
  if v_type='group' and p_permission='CREATE_INVITE_LINK' and v_settings.who_can_create_invite_link='admins_only' and v_role not in ('owner','admin') then return false; end if;
  if v_type='group' and p_permission in ('SEND_MESSAGE','SEND_MEDIA') and v_settings.who_can_send_messages='admins_only' and v_role not in ('owner','admin') then return false; end if;
  if v_type='group' and p_permission='PIN_MESSAGE' and v_settings.who_can_pin='admins_only' and v_role not in ('owner','admin') then return false; end if;
  if v_type='group' and p_permission='EDIT_GROUP_INFO' and v_settings.who_can_edit_info='admins_only' and v_role not in ('owner','admin') then return false; end if;
  return coalesce(v_allowed,false);
 end if;
 return private.default_role_permission(v_type,v_role,v_key,v_settings);
end; $$;

create or replace function public.has_conversation_permission(p_conversation_id uuid,p_permission text,p_user_id uuid default auth.uid())
returns boolean language plpgsql stable security definer set search_path=public,private
as $$
declare v_permission public.conversation_permission_v2; v_role text; v_allowed boolean;
begin
 v_role:=public.conversation_actor_role(p_conversation_id,p_user_id);
 if v_role is null then return false; end if;
 if p_permission='approve_join' or p_permission='mention_all' then
  select enabled into v_allowed from public.conversation_role_permissions where conversation_id=p_conversation_id and role=v_role and permission_key=p_permission;
  if found then return coalesce(v_allowed,false); end if;
  if p_permission='approve_join' then return v_role in ('owner','admin'); end if;
  return v_role in ('owner','admin','moderator');
 end if;
 if p_permission='manage_admins' then return v_role='owner'; end if;
 v_permission:=case p_permission
  when 'send_messages' then 'SEND_MESSAGE'::public.conversation_permission_v2
  when 'send_media' then 'SEND_MEDIA'::public.conversation_permission_v2
  when 'add_members' then 'ADD_MEMBER'::public.conversation_permission_v2
  when 'create_invite_link' then 'CREATE_INVITE_LINK'::public.conversation_permission_v2
  when 'revoke_invite_link' then 'REVOKE_INVITE_LINK'::public.conversation_permission_v2
  when 'pin_messages' then 'PIN_MESSAGE'::public.conversation_permission_v2
  when 'delete_messages' then 'DELETE_ANY_MESSAGE'::public.conversation_permission_v2
  when 'edit_group_info' then 'EDIT_GROUP_INFO'::public.conversation_permission_v2
  when 'mute_members' then 'MUTE_MEMBER'::public.conversation_permission_v2
  when 'ban_members' or 'remove_members' then 'BAN_MEMBER'::public.conversation_permission_v2
  when 'view_members' then 'VIEW_MEMBERS'::public.conversation_permission_v2
  when 'react' then 'REACT'::public.conversation_permission_v2
  when 'comment' then 'COMMENT'::public.conversation_permission_v2
  else null end;
 if v_permission is not null then return private.has_conversation_permission(p_conversation_id,v_permission,p_user_id); end if;
 return false;
end; $$;

create or replace function public.get_conversation_access(p_conversation_id uuid)
returns jsonb language plpgsql stable security definer set search_path=public,private
as $$
declare v_type text; v_role text; v_uid uuid:=auth.uid(); v_comments_enabled boolean;
begin
 if v_uid is null then raise exception using errcode='42501',message='not_authenticated'; end if;
 select type into v_type from public.conversations where id=p_conversation_id;
 v_role:=public.conversation_actor_role(p_conversation_id,v_uid);
 if v_role is null then raise exception using errcode='42501',message='not_a_member'; end if;
 select comments_enabled into v_comments_enabled from public.conversation_settings where conversation_id=p_conversation_id;
 return jsonb_build_object('type',v_type,'role',v_role,'comments_enabled',coalesce(v_comments_enabled,false),'permissions',jsonb_build_object(
  'send_messages',private.has_conversation_permission(p_conversation_id,'SEND_MESSAGE',v_uid),
  'send_media',private.has_conversation_permission(p_conversation_id,'SEND_MEDIA',v_uid),
  'add_members',private.has_conversation_permission(p_conversation_id,'ADD_MEMBER',v_uid),
  'create_invite_link',private.has_conversation_permission(p_conversation_id,'CREATE_INVITE_LINK',v_uid),
  'revoke_invite_link',private.has_conversation_permission(p_conversation_id,'REVOKE_INVITE_LINK',v_uid),
  'pin_messages',private.has_conversation_permission(p_conversation_id,'PIN_MESSAGE',v_uid),
  'delete_messages',private.has_conversation_permission(p_conversation_id,'DELETE_ANY_MESSAGE',v_uid),
  'edit_group_info',private.has_conversation_permission(p_conversation_id,'EDIT_GROUP_INFO',v_uid),
  'manage_admins',private.has_conversation_permission(p_conversation_id,'MANAGE_ADMINS',v_uid),
  'mute_members',private.has_conversation_permission(p_conversation_id,'MUTE_MEMBER',v_uid),
  'ban_members',private.has_conversation_permission(p_conversation_id,'BAN_MEMBER',v_uid),
  'view_members',private.has_conversation_permission(p_conversation_id,'VIEW_MEMBERS',v_uid),
  'react',private.has_conversation_permission(p_conversation_id,'REACT',v_uid),
  'comment',private.has_conversation_permission(p_conversation_id,'COMMENT',v_uid),
  'approve_join',public.has_conversation_permission(p_conversation_id,'approve_join',v_uid),
  'mention_all',public.has_conversation_permission(p_conversation_id,'mention_all',v_uid)
 ));
end; $$;

create or replace function public.get_conversation_permission_matrix(p_conversation_id uuid)
returns table(role text,permission_key text,enabled boolean) language plpgsql stable security definer set search_path=public,private
as $$
declare v_type text; v_settings public.conversation_settings%rowtype; v_role text; v_permission text; v_value boolean;
begin
 if public.conversation_actor_role(p_conversation_id,auth.uid()) not in ('owner','admin') then raise exception using errcode='42501',message='permission_denied'; end if;
 select type into v_type from public.conversations where id=p_conversation_id;
 select * into v_settings from public.conversation_settings where conversation_id=p_conversation_id;
 for v_role in select unnest(case when v_type='group' then array['admin','moderator','member'] else array['admin','moderator','subscriber'] end) loop
  for v_permission in select unnest(array['send_messages','send_media','add_members','remove_members','create_invite_link','revoke_invite_link','pin_messages','delete_messages','edit_group_info','mention_all','mute_members','ban_members','approve_join','view_members','react','comment']) loop
   select enabled into v_value from public.conversation_role_permissions where conversation_id=p_conversation_id and role=v_role and permission_key=v_permission;
   if not found then v_value:=private.default_role_permission(v_type,v_role,v_permission,v_settings); end if;
   if v_type='channel' and v_role<>'admin' and v_permission in ('send_messages','send_media','add_members','create_invite_link','revoke_invite_link','pin_messages','delete_messages','edit_group_info','mute_members','ban_members','approve_join') then v_value:=false; end if;
   if v_permission='delete_messages' and v_role not in ('admin','owner') then v_value:=false; end if;
   return query select v_role,v_permission,coalesce(v_value,false);
  end loop;
 end loop;
end; $$;

create or replace function public.set_conversation_role_permission(p_conversation_id uuid,p_role text,p_permission text,p_enabled boolean)
returns void language plpgsql security definer set search_path=public,private
as $$
declare v_type text;
begin
 if public.conversation_actor_role(p_conversation_id,auth.uid()) not in ('owner','admin') then raise exception using errcode='42501',message='permission_denied'; end if;
 select type into v_type from public.conversations where id=p_conversation_id;
 if p_role not in ('admin','moderator','member','subscriber') then raise exception 'invalid_role'; end if;
 if p_role='admin' and public.conversation_actor_role(p_conversation_id,auth.uid())<>'owner' then raise exception using errcode='42501',message='only_owner_can_change_admin_permissions'; end if;
 if v_type='channel' and p_role<>'admin' and p_permission in ('send_messages','send_media','add_members','create_invite_link','revoke_invite_link','pin_messages','delete_messages','edit_group_info','mute_members','ban_members','approve_join') then raise exception using errcode='42501',message='channel_admin_permission_only'; end if;
 if p_permission='delete_messages' and p_role not in ('admin','owner') then raise exception using errcode='42501',message='delete_any_message_admin_only'; end if;
 if p_permission not in ('send_messages','send_media','add_members','remove_members','create_invite_link','revoke_invite_link','pin_messages','delete_messages','edit_group_info','mention_all','mute_members','ban_members','approve_join','view_members','react','comment') then raise exception 'invalid_permission'; end if;
 insert into public.conversation_role_permissions(conversation_id,role,permission_key,enabled,updated_by,updated_at)
 values(p_conversation_id,p_role,p_permission,p_enabled,auth.uid(),now())
 on conflict(conversation_id,role,permission_key) do update set enabled=excluded.enabled,updated_by=auth.uid(),updated_at=now();
 insert into public.conversation_security_audit(conversation_id,actor_id,action,details)
 values(p_conversation_id,auth.uid(),'role_permission_changed',jsonb_build_object('role',p_role,'permission',p_permission,'enabled',p_enabled));
end; $$;

create or replace function public.update_conversation_security_settings(
 p_conversation_id uuid,p_who_can_add_members public.conversation_actor_scope,p_who_can_create_invite_link public.conversation_actor_scope,
 p_who_can_send_messages public.conversation_actor_scope,p_who_can_pin public.conversation_actor_scope,p_who_can_edit_info public.conversation_actor_scope,
 p_allow_reactions boolean,p_who_can_react public.conversation_actor_scope,p_comments_enabled boolean,p_who_can_comment public.conversation_actor_scope
) returns void language plpgsql security definer set search_path=public,private
as $$
declare v_type text;
begin
 if public.conversation_actor_role(p_conversation_id,auth.uid()) not in ('owner','admin') then raise exception using errcode='42501',message='settings_admin_only'; end if;
 select type into v_type from public.conversations where id=p_conversation_id;
 if v_type='channel' and (p_who_can_send_messages<>'admins_only' or p_who_can_add_members='all_members' or p_who_can_create_invite_link='all_members' or p_who_can_pin='all_members' or p_who_can_edit_info='all_members') then raise exception 'channel_admin_controls_fixed'; end if;
 insert into public.conversation_settings(conversation_id,who_can_add_members,who_can_create_invite_link,who_can_send_messages,who_can_pin,who_can_edit_info,allow_reactions,who_can_react,comments_enabled,who_can_comment,updated_by,updated_at)
 values(p_conversation_id,p_who_can_add_members,p_who_can_create_invite_link,p_who_can_send_messages,p_who_can_pin,p_who_can_edit_info,p_allow_reactions,p_who_can_react,p_comments_enabled,p_who_can_comment,auth.uid(),now())
 on conflict(conversation_id) do update set who_can_add_members=excluded.who_can_add_members,who_can_create_invite_link=excluded.who_can_create_invite_link,
 who_can_send_messages=excluded.who_can_send_messages,who_can_pin=excluded.who_can_pin,who_can_edit_info=excluded.who_can_edit_info,
 allow_reactions=excluded.allow_reactions,who_can_react=excluded.who_can_react,comments_enabled=excluded.comments_enabled,who_can_comment=excluded.who_can_comment,
 updated_by=auth.uid(),updated_at=now();
 update public.conversations set allow_reactions=p_allow_reactions,only_admins_can_add=(p_who_can_add_members<>'all_members'),
 only_admins_can_post=(p_who_can_send_messages<>'all_members') where id=p_conversation_id;
 insert into public.group_audit_logs(conversation_id,actor_id,action,details) values(p_conversation_id,auth.uid(),'settings_updated',jsonb_build_object('who_can_add_members',p_who_can_add_members,'who_can_create_invite_link',p_who_can_create_invite_link,'who_can_send_messages',p_who_can_send_messages,'who_can_pin',p_who_can_pin,'who_can_edit_info',p_who_can_edit_info,'allow_reactions',p_allow_reactions,'who_can_react',p_who_can_react,'comments_enabled',p_comments_enabled,'who_can_comment',p_who_can_comment));
 insert into public.conversation_security_audit(conversation_id,actor_id,action,details) values(p_conversation_id,auth.uid(),'settings_updated',jsonb_build_object('who_can_add_members',p_who_can_add_members,'who_can_create_invite_link',p_who_can_create_invite_link,'who_can_send_messages',p_who_can_send_messages,'who_can_pin',p_who_can_pin,'who_can_edit_info',p_who_can_edit_info,'allow_reactions',p_allow_reactions,'who_can_react',p_who_can_react,'comments_enabled',p_comments_enabled,'who_can_comment',p_who_can_comment));
end; $$;

create or replace function public.get_active_conversation_invite(p_conversation_id uuid)
returns jsonb language plpgsql stable security definer set search_path=public,private
as $$
declare v_link public.conversation_invite_links%rowtype; v_can_revoke boolean; v_count integer;
begin
 if public.conversation_actor_role(p_conversation_id,auth.uid()) is null then raise exception using errcode='42501',message='not_a_member'; end if;
 if not private.has_conversation_permission(p_conversation_id,'CREATE_INVITE_LINK'::public.conversation_permission_v2,auth.uid()) and not private.has_conversation_permission(p_conversation_id,'REVOKE_INVITE_LINK'::public.conversation_permission_v2,auth.uid()) then raise exception using errcode='42501',message='invite_management_not_permitted'; end if;
 v_can_revoke:=private.has_conversation_permission(p_conversation_id,'REVOKE_INVITE_LINK'::public.conversation_permission_v2,auth.uid());
 select count(*) into v_count from public.conversation_invite_links where conversation_id=p_conversation_id and revoked_at is null and (expires_at is null or expires_at>now()) and (max_uses is null or use_count<max_uses);
 select * into v_link from public.conversation_invite_links where conversation_id=p_conversation_id and revoked_at is null and (expires_at is null or expires_at>now()) and (max_uses is null or use_count<max_uses) order by created_at desc limit 1;
 if not found then return jsonb_build_object('active_count',0,'can_revoke',v_can_revoke); end if;
 return jsonb_build_object('id',v_link.id,'created_at',v_link.created_at,'expires_at',v_link.expires_at,'max_uses',v_link.max_uses,'use_count',v_link.use_count,'requires_approval',v_link.requires_approval,'active_count',v_count,'can_revoke',v_can_revoke);
end; $$;

create or replace function public.create_secure_conversation_invite(p_conversation_id uuid,p_expires_at timestamptz default null,p_max_uses integer default null,p_requires_approval boolean default false)
returns jsonb language plpgsql security definer set search_path=public,private,extensions
as $$
declare v_token text; v_id uuid; v_can_revoke boolean; v_active_count integer;
begin
 if not private.has_conversation_permission(p_conversation_id,'CREATE_INVITE_LINK'::public.conversation_permission_v2,auth.uid()) then raise exception using errcode='42501',message='create_invite_not_permitted'; end if;
 if p_max_uses is not null and (p_max_uses<1 or p_max_uses>10000) then raise exception 'invalid_max_uses'; end if;
 if p_expires_at is not null and (p_expires_at<=now() or p_expires_at>now()+interval '1 year') then raise exception 'invalid_expiration'; end if;
 perform private.consume_conversation_rate_limit(p_conversation_id,'create_invite',5,3600);
 v_token:=encode(extensions.gen_random_bytes(32),'hex');
 insert into public.conversation_invite_links(conversation_id,token_hash,created_by,expires_at,max_uses,requires_approval)
 values(p_conversation_id,encode(extensions.digest(v_token,'sha256'),'hex'),auth.uid(),p_expires_at,p_max_uses,p_requires_approval) returning id into v_id;
 v_can_revoke:=private.has_conversation_permission(p_conversation_id,'REVOKE_INVITE_LINK'::public.conversation_permission_v2,auth.uid());
 select count(*) into v_active_count from public.conversation_invite_links where conversation_id=p_conversation_id and revoked_at is null and (expires_at is null or expires_at>now()) and (max_uses is null or use_count<max_uses);
 insert into public.conversation_security_audit(conversation_id,actor_id,action,invite_link_id,details) values(p_conversation_id,auth.uid(),'invite_created',v_id,jsonb_build_object('expires_at',p_expires_at,'max_uses',p_max_uses,'requires_approval',p_requires_approval));
 insert into public.group_audit_logs(conversation_id,actor_id,action,details) values(p_conversation_id,auth.uid(),'invite_created',jsonb_build_object('invite_id',v_id));
 return jsonb_build_object('id',v_id,'token',v_token,'expires_at',p_expires_at,'max_uses',p_max_uses,'requires_approval',p_requires_approval,'can_revoke',v_can_revoke,'active_count',v_active_count);
end; $$;

create or replace function public.revoke_secure_conversation_invite(p_invite_link_id uuid)
returns void language plpgsql security definer set search_path=public,private
as $$
declare v_conversation_id uuid;
begin
 select conversation_id into v_conversation_id from public.conversation_invite_links where id=p_invite_link_id and revoked_at is null for update;
 if v_conversation_id is null then raise exception 'invite_not_active'; end if;
 if not private.has_conversation_permission(v_conversation_id,'REVOKE_INVITE_LINK'::public.conversation_permission_v2,auth.uid()) then raise exception using errcode='42501',message='revoke_invite_not_permitted'; end if;
 update public.conversation_invite_links set revoked_at=now() where id=p_invite_link_id;
 insert into public.conversation_security_audit(conversation_id,actor_id,action,invite_link_id) values(v_conversation_id,auth.uid(),'invite_revoked',p_invite_link_id);
 insert into public.group_audit_logs(conversation_id,actor_id,action,details) values(v_conversation_id,auth.uid(),'invite_revoked',jsonb_build_object('invite_id',p_invite_link_id));
end; $$;

create or replace function public.revoke_all_conversation_invites(p_conversation_id uuid)
returns integer language plpgsql security definer set search_path=public,private
as $$
declare v_count integer;
begin
 if not private.has_conversation_permission(p_conversation_id,'REVOKE_INVITE_LINK'::public.conversation_permission_v2,auth.uid()) then raise exception using errcode='42501',message='revoke_invite_not_permitted'; end if;
 update public.conversation_invite_links set revoked_at=now() where conversation_id=p_conversation_id and revoked_at is null;
 get diagnostics v_count=row_count;
 insert into public.conversation_security_audit(conversation_id,actor_id,action,details) values(p_conversation_id,auth.uid(),'all_invites_revoked',jsonb_build_object('count',v_count));
 insert into public.group_audit_logs(conversation_id,actor_id,action,details) values(p_conversation_id,auth.uid(),'all_invites_revoked',jsonb_build_object('count',v_count));
 return v_count;
end; $$;

create or replace function public.join_conversation_with_invite(p_token text)
returns jsonb language plpgsql security definer set search_path=public,private,extensions
as $$
declare v_link public.conversation_invite_links%rowtype; v_type text; v_public boolean; v_join_approval boolean; v_uid uuid:=auth.uid(); v_rows integer;
begin
 if v_uid is null then raise exception using errcode='42501',message='not_authenticated'; end if;
 if p_token is null or length(p_token)<>64 or p_token !~ '^[a-f0-9]{64}$' then raise exception 'invite_invalid'; end if;
 select * into v_link from public.conversation_invite_links where token_hash=encode(extensions.digest(p_token,'sha256'),'hex') for update;
 if not found or v_link.revoked_at is not null then raise exception 'invite_invalid'; end if;
 if v_link.expires_at is not null and v_link.expires_at<=now() then raise exception 'invite_expired'; end if;
 if v_link.max_uses is not null and v_link.use_count>=v_link.max_uses then raise exception 'invite_limit_reached'; end if;
 perform private.consume_conversation_rate_limit(v_link.conversation_id,'join_invite',10,60);
 if exists(select 1 from public.group_banned_members where conversation_id=v_link.conversation_id and user_id=v_uid) then raise exception using errcode='42501',message='user_banned'; end if;
 if exists(select 1 from public.conversation_members where conversation_id=v_link.conversation_id and user_id=v_uid) then return jsonb_build_object('status','already_member','conversation_id',v_link.conversation_id); end if;
 select type,is_public,join_approval into v_type,v_public,v_join_approval from public.conversations where id=v_link.conversation_id;
 if v_type not in ('group','channel') then raise exception 'conversation_not_found'; end if;
 if v_link.requires_approval or v_join_approval or not coalesce(v_public,false) then
  insert into public.conversation_join_requests(conversation_id,user_id,invite_link_id,status) values(v_link.conversation_id,v_uid,v_link.id,'pending')
  on conflict(conversation_id,user_id) do update set invite_link_id=excluded.invite_link_id,status='pending',created_at=now(),reviewed_by=null,reviewed_at=null;
  update public.conversation_invite_links set use_count=use_count+1 where id=v_link.id;
  insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id,invite_link_id) values(v_link.conversation_id,v_uid,'join_requested_by_invite',v_uid,v_link.id);
  return jsonb_build_object('status','pending_approval','conversation_id',v_link.conversation_id);
 end if;
 insert into public.conversation_members(conversation_id,user_id,role) values(v_link.conversation_id,v_uid,case when v_type='channel' then 'subscriber' else 'member' end) on conflict(conversation_id,user_id) do nothing;
 get diagnostics v_rows=row_count;
 if v_rows>0 then
  update public.conversation_invite_links set use_count=use_count+1 where id=v_link.id;
  insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id,invite_link_id) values(v_link.conversation_id,v_uid,'member_joined_by_invite',v_uid,v_link.id);
  insert into public.group_audit_logs(conversation_id,actor_id,action,target_user_id) values(v_link.conversation_id,v_uid,'joined_by_link',v_uid);
 end if;
 return jsonb_build_object('status','joined','conversation_id',v_link.conversation_id);
end; $$;

create or replace function public.review_conversation_join_request(p_request_id uuid,p_approve boolean)
returns void language plpgsql security definer set search_path=public,private
as $$
declare v_request public.conversation_join_requests%rowtype; v_type text;
begin
 select * into v_request from public.conversation_join_requests where id=p_request_id for update;
 if not found then raise exception 'request_not_found'; end if;
 if not public.has_conversation_permission(v_request.conversation_id,'approve_join',auth.uid()) then raise exception using errcode='42501',message='approve_join_not_permitted'; end if;
 if p_approve and exists(select 1 from public.group_banned_members where conversation_id=v_request.conversation_id and user_id=v_request.user_id) then raise exception using errcode='42501',message='user_banned'; end if;
 update public.conversation_join_requests set status=case when p_approve then 'approved' else 'rejected' end,reviewed_by=auth.uid(),reviewed_at=now() where id=p_request_id;
 if p_approve then
  select type into v_type from public.conversations where id=v_request.conversation_id;
  insert into public.conversation_members(conversation_id,user_id,role) values(v_request.conversation_id,v_request.user_id,case when v_type='channel' then 'subscriber' else 'member' end) on conflict(conversation_id,user_id) do nothing;
 end if;
 insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id,details)
 values(v_request.conversation_id,auth.uid(),case when p_approve then 'join_request_approved' else 'join_request_rejected' end,v_request.user_id,jsonb_build_object('request_id',p_request_id));
end; $$;

create or replace function public.get_active_conversation_invite(p_conversation_id uuid)
returns jsonb language plpgsql stable security definer set search_path=public,private
as $$
declare v_link public.conversation_invite_links%rowtype; v_can_revoke boolean; v_count integer;
begin
 if public.conversation_actor_role(p_conversation_id,auth.uid()) is null then raise exception using errcode='42501',message='not_a_member'; end if;
 if not private.has_conversation_permission(p_conversation_id,'CREATE_INVITE_LINK'::public.conversation_permission_v2,auth.uid()) and not private.has_conversation_permission(p_conversation_id,'REVOKE_INVITE_LINK'::public.conversation_permission_v2,auth.uid()) then raise exception using errcode='42501',message='invite_management_not_permitted'; end if;
 v_can_revoke:=private.has_conversation_permission(p_conversation_id,'REVOKE_INVITE_LINK'::public.conversation_permission_v2,auth.uid());
 select count(*) into v_count from public.conversation_invite_links where conversation_id=p_conversation_id and revoked_at is null and (expires_at is null or expires_at>now()) and (max_uses is null or use_count<max_uses);
 select * into v_link from public.conversation_invite_links where conversation_id=p_conversation_id and revoked_at is null and (expires_at is null or expires_at>now()) and (max_uses is null or use_count<max_uses) order by created_at desc limit 1;
 if not found then return jsonb_build_object('active_count',0,'can_revoke',v_can_revoke); end if;
 return jsonb_build_object('id',v_link.id,'created_at',v_link.created_at,'expires_at',v_link.expires_at,'max_uses',v_link.max_uses,'use_count',v_link.use_count,'requires_approval',v_link.requires_approval,'active_count',v_count,'can_revoke',v_can_revoke);
end; $$;

create or replace function public.list_conversation_join_requests(p_conversation_id uuid)
returns table(id uuid,user_id uuid,created_at timestamptz,status text,invite_link_id uuid)
language plpgsql stable security definer set search_path=public,private
as $$
begin
 if not public.has_conversation_permission(p_conversation_id,'approve_join',auth.uid()) then raise exception using errcode='42501',message='approve_join_not_permitted'; end if;
 return query select r.id,r.user_id,r.created_at,r.status,r.invite_link_id from public.conversation_join_requests r
 where r.conversation_id=p_conversation_id and r.status='pending' order by r.created_at asc;
end; $$;

create or replace function public.add_group_members(p_conversation_id uuid,p_user_ids uuid[])
returns integer language plpgsql security definer set search_path=public,private
as $$
declare v_added integer:=0; v_target uuid;
begin
 if not private.has_conversation_permission(p_conversation_id,'ADD_MEMBER'::public.conversation_permission_v2,auth.uid()) then raise exception using errcode='42501',message='add_members_not_permitted'; end if;
 if not exists(select 1 from public.conversations where id=p_conversation_id and type='group') then raise exception 'not_group'; end if;
 if coalesce(array_length(p_user_ids,1),0)>20 then raise exception 'too_many_members_per_request'; end if;
 perform private.consume_conversation_rate_limit(p_conversation_id,'add_member',20,3600);
 foreach v_target in array coalesce(p_user_ids,'{}'::uuid[]) loop
  if v_target is null or v_target=auth.uid() or exists(select 1 from public.group_banned_members where conversation_id=p_conversation_id and user_id=v_target) then continue; end if;
  insert into public.conversation_members(conversation_id,user_id,role) values(p_conversation_id,v_target,'member') on conflict do nothing;
  if found then
   v_added:=v_added+1;
   insert into public.group_audit_logs(conversation_id,actor_id,action,target_user_id) values(p_conversation_id,auth.uid(),'member_added',v_target);
   insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id) values(p_conversation_id,auth.uid(),'group_member_added',v_target);
  end if;
 end loop;
 return v_added;
end; $$;

create or replace function public.add_channel_subscribers(p_conversation_id uuid,p_user_ids uuid[])
returns integer language plpgsql security definer set search_path=public,private
as $$
declare v_added integer:=0; v_target uuid;
begin
 if not private.has_conversation_permission(p_conversation_id,'ADD_MEMBER'::public.conversation_permission_v2,auth.uid()) then raise exception using errcode='42501',message='add_subscribers_not_permitted'; end if;
 if not exists(select 1 from public.conversations where id=p_conversation_id and type='channel') then raise exception 'not_channel'; end if;
 if coalesce(array_length(p_user_ids,1),0)>50 then raise exception 'too_many_subscribers_per_request'; end if;
 perform private.consume_conversation_rate_limit(p_conversation_id,'add_member',20,3600);
 foreach v_target in array coalesce(p_user_ids,'{}'::uuid[]) loop
  if v_target is null or v_target=auth.uid() or exists(select 1 from public.group_banned_members where conversation_id=p_conversation_id and user_id=v_target) then continue; end if;
  insert into public.conversation_members(conversation_id,user_id,role) values(p_conversation_id,v_target,'subscriber') on conflict do nothing;
  if found then v_added:=v_added+1; insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id) values(p_conversation_id,auth.uid(),'channel_subscriber_added',v_target); end if;
 end loop;
 return v_added;
end; $$;

create or replace function private.enforce_conversation_message_rate_limit()
returns trigger language plpgsql security definer set search_path=public,private
as $$
declare v_permission public.conversation_permission_v2; v_type text;
begin
 if auth.uid() is null or new.sender_id<>auth.uid() then raise exception using errcode='42501',message='not_authenticated'; end if;
 select type into v_type from public.conversations where id=new.conversation_id;
 v_permission:=case when lower(coalesce(new.message_type,'text')) in ('text','system') then 'SEND_MESSAGE'::public.conversation_permission_v2 else 'SEND_MEDIA'::public.conversation_permission_v2 end;
 if v_type in ('group','channel') and not private.has_conversation_permission(new.conversation_id,v_permission,new.sender_id) then raise exception using errcode='42501',message='send_message_not_permitted'; end if;
 if v_permission='SEND_MESSAGE' then perform private.consume_conversation_rate_limit(new.conversation_id,'send_message',20,10);
 else perform private.consume_conversation_rate_limit(new.conversation_id,'send_media',8,60); end if;
 return new;
end; $$;
drop trigger if exists enforce_conversation_message_rate_limit on public.messages;
create trigger enforce_conversation_message_rate_limit before insert on public.messages for each row execute function private.enforce_conversation_message_rate_limit();

create or replace function private.enforce_message_update_delete_permission()
returns trigger language plpgsql security definer set search_path=public,private
as $$
begin
 if tg_op='DELETE' then
  if old.sender_id<>auth.uid() and not private.has_conversation_permission(old.conversation_id,'DELETE_ANY_MESSAGE'::public.conversation_permission_v2,auth.uid()) then raise exception using errcode='42501',message='delete_any_message_not_permitted'; end if;
  if old.sender_id<>auth.uid() then
   insert into public.group_audit_logs(conversation_id,actor_id,action,target_user_id,details) values(old.conversation_id,auth.uid(),'message_deleted',old.sender_id,jsonb_build_object('message_id',old.id));
   insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id,details) values(old.conversation_id,auth.uid(),'message_deleted',old.sender_id,jsonb_build_object('message_id',old.id));
  end if;
  return old;
 end if;
 if new.sender_id is distinct from old.sender_id or new.conversation_id is distinct from old.conversation_id then raise exception using errcode='42501',message='message_identity_immutable'; end if;
 if old.sender_id<>auth.uid() and not private.has_conversation_permission(old.conversation_id,'DELETE_ANY_MESSAGE'::public.conversation_permission_v2,auth.uid()) then raise exception using errcode='42501',message='edit_any_message_not_permitted'; end if;
 return new;
end; $$;
drop trigger if exists enforce_message_update_delete_permission on public.messages;
create trigger enforce_message_update_delete_permission before update or delete on public.messages for each row execute function private.enforce_message_update_delete_permission();

create or replace function private.enforce_channel_comment_rate_limit()
returns trigger language plpgsql security definer set search_path=public,private
as $$
begin
 if auth.uid() is null or new.user_id<>auth.uid() then raise exception using errcode='42501',message='not_authenticated'; end if;
 if not private.has_conversation_permission(new.conversation_id,'COMMENT'::public.conversation_permission_v2,auth.uid()) then raise exception using errcode='42501',message='comment_not_permitted'; end if;
 perform private.consume_conversation_rate_limit(new.conversation_id,'channel_comment',10,60);
 return new;
end; $$;
drop trigger if exists enforce_channel_comment_rate_limit on public.channel_post_comments;
create trigger enforce_channel_comment_rate_limit before insert on public.channel_post_comments for each row execute function private.enforce_channel_comment_rate_limit();

drop policy if exists channel_comments_select_member on public.channel_post_comments;
create policy channel_comments_select_member on public.channel_post_comments for select to authenticated
using(exists(select 1 from public.conversation_members m where m.conversation_id=channel_post_comments.conversation_id and m.user_id=(select auth.uid())));
drop policy if exists channel_comments_insert_member on public.channel_post_comments;
create policy channel_comments_insert_member on public.channel_post_comments for insert to authenticated
with check(user_id=(select auth.uid())
 and exists(select 1 from public.conversation_members m where m.conversation_id=channel_post_comments.conversation_id and m.user_id=(select auth.uid()))
 and private.has_conversation_permission(conversation_id,'COMMENT'::public.conversation_permission_v2,(select auth.uid()))
 and exists(select 1 from public.messages p where p.id=channel_post_comments.post_id and p.conversation_id=channel_post_comments.conversation_id));
drop policy if exists channel_comments_update_own on public.channel_post_comments;
create policy channel_comments_update_own on public.channel_post_comments for update to authenticated
using(user_id=(select auth.uid()) and deleted_at is null
 and exists(select 1 from public.conversation_members m where m.conversation_id=channel_post_comments.conversation_id and m.user_id=(select auth.uid()))
 and private.has_conversation_permission(conversation_id,'COMMENT'::public.conversation_permission_v2,(select auth.uid())))
with check(user_id=(select auth.uid())
 and exists(select 1 from public.conversation_members m where m.conversation_id=channel_post_comments.conversation_id and m.user_id=(select auth.uid()))
 and private.has_conversation_permission(conversation_id,'COMMENT'::public.conversation_permission_v2,(select auth.uid()))
 and exists(select 1 from public.messages p where p.id=channel_post_comments.post_id and p.conversation_id=channel_post_comments.conversation_id));
drop policy if exists channel_comments_delete_own_or_admin on public.channel_post_comments;
create policy channel_comments_delete_own_or_admin on public.channel_post_comments for delete to authenticated
using(user_id=(select auth.uid()) or private.has_conversation_permission(conversation_id,'DELETE_ANY_MESSAGE'::public.conversation_permission_v2,(select auth.uid())));
grant select,insert,update,delete on public.channel_post_comments to authenticated;

do $$ begin
 if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='chat_mutes') then alter publication supabase_realtime add table public.chat_mutes; end if;
end $$;

drop trigger if exists trg_conversation_invite_code on public.conversations;


-- Keep legacy settings columns synchronized with the normalized settings row.
create or replace function private.sync_conversation_legacy_settings()
returns trigger language plpgsql security definer set search_path=public,private
as $$
begin
 if new.type in ('group','channel') then
  insert into public.conversation_settings(conversation_id,who_can_add_members,who_can_send_messages,allow_reactions,updated_at)
  values(new.id,case when coalesce(new.only_admins_can_add,false) then 'admins_only'::public.conversation_actor_scope else 'all_members'::public.conversation_actor_scope end,
   case when new.type='channel' or coalesce(new.only_admins_can_post,false) then 'admins_only'::public.conversation_actor_scope else 'all_members'::public.conversation_actor_scope end,
   coalesce(new.allow_reactions,true),now())
  on conflict(conversation_id) do update set
   who_can_add_members=excluded.who_can_add_members,
   who_can_send_messages=excluded.who_can_send_messages,
   allow_reactions=excluded.allow_reactions,updated_at=now();
 end if;
 return new;
end; $$;
drop trigger if exists trg_conversation_sync_settings on public.conversations;
create trigger trg_conversation_sync_settings after update of only_admins_can_post,only_admins_can_add,allow_reactions on public.conversations
for each row execute function private.sync_conversation_legacy_settings();

-- Remove bootstrap rows so computed defaults remain governed by per-chat settings.
delete from public.conversation_role_permissions where updated_by is null;

create or replace function public.update_group_settings(
 p_conversation_id uuid,p_title text,p_description text,p_avatar_url text,p_is_public boolean,p_username text,
 p_join_approval boolean,p_only_admins_can_post boolean,p_only_admins_can_add boolean,p_auto_delete_seconds integer,p_allow_reactions boolean
) returns void language plpgsql security definer set search_path=public,private
as $$
declare uid uuid:=auth.uid(); v_type text; v_role text; current_row public.conversations%rowtype;
 clean_username text:=nullif(lower(trim(coalesce(p_username,''))),'');
 v_auto_delete_seconds integer;
begin
 if uid is null then raise exception using errcode='42501',message='not_authenticated'; end if;
 select * into current_row from public.conversations where id=p_conversation_id and type in ('group','channel');
 if not found then raise exception 'conversation_not_found'; end if;
 v_type:=current_row.type; v_role:=public.conversation_actor_role(p_conversation_id,uid);
 if not private.has_conversation_permission(p_conversation_id,'EDIT_GROUP_INFO'::public.conversation_permission_v2,uid) then raise exception using errcode='42501',message='edit_group_not_permitted'; end if;
 if v_role not in ('owner','admin') and (
  coalesce(p_is_public,current_row.is_public) is distinct from current_row.is_public
  or (p_username is not null and clean_username is distinct from lower(coalesce(current_row.username,'')))
  or coalesce(p_join_approval,current_row.join_approval) is distinct from current_row.join_approval
  or coalesce(p_only_admins_can_post,current_row.only_admins_can_post) is distinct from current_row.only_admins_can_post
  or coalesce(p_only_admins_can_add,current_row.only_admins_can_add) is distinct from current_row.only_admins_can_add
  or coalesce(p_auto_delete_seconds,current_row.auto_delete_seconds) is distinct from current_row.auto_delete_seconds
  or coalesce(p_allow_reactions,current_row.allow_reactions) is distinct from current_row.allow_reactions
 ) then raise exception using errcode='42501',message='security_settings_admin_only'; end if;
 if v_type='channel' and coalesce(p_only_admins_can_post,current_row.only_admins_can_post)=false then raise exception 'channel_posting_admin_only'; end if;
 if p_auto_delete_seconds is not null and p_auto_delete_seconds not in (0,86400,604800,2592000) then raise exception 'invalid_auto_delete_seconds'; end if;
 if coalesce(p_is_public,current_row.is_public) and clean_username is null and coalesce(current_row.username,'')='' then raise exception 'public_conversation_requires_username'; end if;
 if clean_username is not null and clean_username !~ '^[a-z0-9_]{3,32}$' then raise exception 'invalid_conversation_username'; end if;
 if clean_username is not null and exists(select 1 from public.conversations where lower(username)=clean_username and id<>p_conversation_id) then raise exception 'username_taken'; end if;
 update public.conversations set title=coalesce(nullif(trim(p_title),''),title),description=coalesce(p_description,description),avatar_url=coalesce(p_avatar_url,avatar_url),
  is_public=coalesce(p_is_public,is_public),username=case when p_username is null then username else clean_username end,
  join_approval=coalesce(p_join_approval,join_approval),only_admins_can_post=coalesce(p_only_admins_can_post,only_admins_can_post),
  only_admins_can_add=coalesce(p_only_admins_can_add,only_admins_can_add),auto_delete_seconds=coalesce(p_auto_delete_seconds,auto_delete_seconds),
  allow_reactions=coalesce(p_allow_reactions,allow_reactions) where id=p_conversation_id;
 if p_auto_delete_seconds is not null then
  select auto_delete_seconds into v_auto_delete_seconds from public.conversations where id=p_conversation_id;
  if coalesce(v_auto_delete_seconds,0)=0 then delete from public.message_ttl where conversation_id=p_conversation_id;
  else insert into public.message_ttl(conversation_id,ttl_seconds,enabled_by,updated_at) values(p_conversation_id,v_auto_delete_seconds,uid,now())
   on conflict(conversation_id) do update set ttl_seconds=excluded.ttl_seconds,enabled_by=excluded.enabled_by,updated_at=now(); end if;
 end if;
 insert into public.group_audit_logs(conversation_id,actor_id,action,details) values(p_conversation_id,uid,'settings_updated',jsonb_build_object('title',p_title,'is_public',p_is_public,'username',clean_username,'join_approval',p_join_approval,'only_admins_can_post',p_only_admins_can_post,'only_admins_can_add',p_only_admins_can_add,'auto_delete_seconds',p_auto_delete_seconds,'allow_reactions',p_allow_reactions));
 insert into public.conversation_security_audit(conversation_id,actor_id,action,details) values(p_conversation_id,uid,'settings_updated',jsonb_build_object('title',p_title,'is_public',p_is_public,'username',clean_username,'join_approval',p_join_approval));
end; $$;

create or replace function public.set_group_permissions(p_conversation_id uuid,p_allow_reactions boolean,p_allow_member_add boolean)
returns boolean language plpgsql security definer set search_path=public,private
as $$
begin
 if public.conversation_actor_role(p_conversation_id,auth.uid()) not in ('owner','admin') then raise exception using errcode='42501',message='settings_admin_only'; end if;
 update public.conversation_settings set allow_reactions=p_allow_reactions,
  who_can_add_members=case when p_allow_member_add then 'all_members'::public.conversation_actor_scope else 'admins_only'::public.conversation_actor_scope end,
  updated_by=auth.uid(),updated_at=now() where conversation_id=p_conversation_id;
 update public.conversations set allow_reactions=p_allow_reactions,only_admins_can_add=not p_allow_member_add where id=p_conversation_id and type='group';
 insert into public.group_audit_logs(conversation_id,actor_id,action,details) values(p_conversation_id,auth.uid(),'settings_updated',jsonb_build_object('allow_reactions',p_allow_reactions,'allow_member_add',p_allow_member_add));
 insert into public.conversation_security_audit(conversation_id,actor_id,action,details) values(p_conversation_id,auth.uid(),'settings_updated',jsonb_build_object('allow_reactions',p_allow_reactions,'allow_member_add',p_allow_member_add));
 return true;
end; $$;

create or replace function public.set_group_member_role(p_conversation_id uuid,p_user_id uuid,p_role text)
returns void language plpgsql security definer set search_path=public,private
as $$
begin
 if not private.has_conversation_permission(p_conversation_id,'MANAGE_ADMINS'::public.conversation_permission_v2,auth.uid()) then raise exception using errcode='42501',message='owner_only'; end if;
 if p_role not in ('member','moderator','admin') then raise exception 'invalid_role'; end if;
 if exists(select 1 from public.conversations where id=p_conversation_id and created_by=p_user_id) then raise exception 'cannot_change_owner'; end if;
 update public.conversation_members set role=p_role where conversation_id=p_conversation_id and user_id=p_user_id;
 if not found then raise exception 'member_not_found'; end if;
 if p_role='admin' then
  insert into public.conversation_admins(conversation_id,user_id,role) values(p_conversation_id,p_user_id,'admin') on conflict(conversation_id,user_id) do update set role='admin';
  insert into public.group_admin_permissions(conversation_id,user_id) values(p_conversation_id,p_user_id) on conflict do nothing;
 else delete from public.conversation_admins where conversation_id=p_conversation_id and user_id=p_user_id; end if;
 insert into public.group_audit_logs(conversation_id,actor_id,action,target_user_id,details) values(p_conversation_id,auth.uid(),'role_changed',p_user_id,jsonb_build_object('role',p_role));
 insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id,details) values(p_conversation_id,auth.uid(),'role_changed',p_user_id,jsonb_build_object('role',p_role));
end; $$;

create or replace function public.pin_group_message(p_conversation_id uuid,p_message_id uuid)
returns boolean language plpgsql security definer set search_path=public,private
as $$
begin
 if not private.has_conversation_permission(p_conversation_id,'PIN_MESSAGE'::public.conversation_permission_v2,auth.uid()) then raise exception using errcode='42501',message='pin_messages_not_permitted'; end if;
 if not exists(select 1 from public.messages where id=p_message_id and conversation_id=p_conversation_id and deleted_at is null) then raise exception 'message_not_found'; end if;
 insert into public.group_pinned_messages(conversation_id,message_id,pinned_by) values(p_conversation_id,p_message_id,auth.uid()) on conflict do nothing;
 insert into public.group_audit_logs(conversation_id,actor_id,action,details) values(p_conversation_id,auth.uid(),'message_pinned',jsonb_build_object('message_id',p_message_id));
 insert into public.conversation_security_audit(conversation_id,actor_id,action,details) values(p_conversation_id,auth.uid(),'message_pinned',jsonb_build_object('message_id',p_message_id));
 return true;
end; $$;

create or replace function public.ban_group_member(p_conversation_id uuid,p_user_id uuid,p_reason text default null)
returns void language plpgsql security definer set search_path=public,private
as $$
begin
 if not private.has_conversation_permission(p_conversation_id,'BAN_MEMBER'::public.conversation_permission_v2,auth.uid()) then raise exception using errcode='42501',message='ban_member_not_permitted'; end if;
 if exists(select 1 from public.conversations where id=p_conversation_id and created_by=p_user_id) then raise exception 'cannot_ban_owner'; end if;
 if p_user_id=auth.uid() then raise exception 'cannot_ban_self'; end if;
 if not exists(select 1 from public.conversation_members where conversation_id=p_conversation_id and user_id=p_user_id) then raise exception 'member_not_found'; end if;
 insert into public.group_banned_members(conversation_id,user_id,banned_by,reason) values(p_conversation_id,p_user_id,auth.uid(),nullif(trim(coalesce(p_reason,'')),''))
 on conflict(conversation_id,user_id) do update set banned_by=excluded.banned_by,reason=excluded.reason,created_at=now();
 delete from public.conversation_members where conversation_id=p_conversation_id and user_id=p_user_id;
 delete from public.conversation_admins where conversation_id=p_conversation_id and user_id=p_user_id;
 insert into public.group_audit_logs(conversation_id,actor_id,action,target_user_id) values(p_conversation_id,auth.uid(),'member_banned',p_user_id);
 insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id,details) values(p_conversation_id,auth.uid(),'member_banned',p_user_id,jsonb_build_object('reason',p_reason));
end; $$;

create or replace function public.restrict_group_member(p_conversation_id uuid,p_user_id uuid,p_can_send_messages boolean,p_can_send_media boolean,p_can_send_links boolean,p_expires_at timestamptz)
returns void language plpgsql security definer set search_path=public,private
as $$
begin
 if not private.has_conversation_permission(p_conversation_id,'MUTE_MEMBER'::public.conversation_permission_v2,auth.uid()) then raise exception using errcode='42501',message='mute_member_not_permitted'; end if;
 if not exists(select 1 from public.conversation_members where conversation_id=p_conversation_id and user_id=p_user_id) then raise exception 'member_not_found'; end if;
 insert into public.group_member_restrictions(conversation_id,user_id,can_send_messages,can_send_media,can_send_links,expires_at,created_at)
 values(p_conversation_id,p_user_id,p_can_send_messages,p_can_send_media,p_can_send_links,p_expires_at,now())
 on conflict(conversation_id,user_id) do update set can_send_messages=excluded.can_send_messages,can_send_media=excluded.can_send_media,can_send_links=excluded.can_send_links,expires_at=excluded.expires_at;
 insert into public.group_audit_logs(conversation_id,actor_id,action,target_user_id) values(p_conversation_id,auth.uid(),'member_restricted',p_user_id);
 insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id,details) values(p_conversation_id,auth.uid(),'member_restricted',p_user_id,jsonb_build_object('can_send_messages',p_can_send_messages,'can_send_media',p_can_send_media,'expires_at',p_expires_at));
end; $$;

create or replace function public.add_group_member(p_conversation_id uuid,p_user_id uuid)
returns void language plpgsql security definer set search_path=public,private
as $$
begin
 if not private.has_conversation_permission(p_conversation_id,'ADD_MEMBER'::public.conversation_permission_v2,auth.uid()) then raise exception using errcode='42501',message='add_members_not_permitted'; end if;
 if not exists(select 1 from public.conversations where id=p_conversation_id and type='group') then raise exception 'not_group'; end if;
 perform private.consume_conversation_rate_limit(p_conversation_id,'add_member',20,3600);
 if not exists(select 1 from auth.users where id=p_user_id) then raise exception 'user_not_found'; end if;
 if exists(select 1 from public.group_banned_members where conversation_id=p_conversation_id and user_id=p_user_id) then raise exception 'user_banned'; end if;
 insert into public.conversation_members(conversation_id,user_id,role) values(p_conversation_id,p_user_id,'member') on conflict do nothing;
 if found then
  insert into public.group_audit_logs(conversation_id,actor_id,action,target_user_id) values(p_conversation_id,auth.uid(),'member_added',p_user_id);
  insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id) values(p_conversation_id,auth.uid(),'group_member_added',p_user_id);
 end if;
end; $$;

create or replace function public.remove_group_member(p_conversation_id uuid,p_user_id uuid)
returns boolean language plpgsql security definer set search_path=public,private
as $$
begin
 if not private.has_conversation_permission(p_conversation_id,'BAN_MEMBER'::public.conversation_permission_v2,auth.uid()) then raise exception using errcode='42501',message='remove_member_not_permitted'; end if;
 if not exists(select 1 from public.conversations where id=p_conversation_id and type='group') then raise exception 'not_group'; end if;
 if exists(select 1 from public.conversations where id=p_conversation_id and created_by=p_user_id) then raise exception 'cannot_remove_owner'; end if;
 delete from public.conversation_members where conversation_id=p_conversation_id and user_id=p_user_id;
 if found then
  delete from public.conversation_admins where conversation_id=p_conversation_id and user_id=p_user_id;
  insert into public.group_audit_logs(conversation_id,actor_id,action,target_user_id) values(p_conversation_id,auth.uid(),'member_removed',p_user_id);
  insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id) values(p_conversation_id,auth.uid(),'group_member_removed',p_user_id);
 end if;
 return found;
end; $$;

create or replace function public.delete_group_message_for_everyone(p_conversation_id uuid,p_message_id uuid)
returns void language plpgsql security definer set search_path=public,private
as $$
declare v_sender uuid; v_type text;
begin
 select m.sender_id,c.type into v_sender,v_type from public.messages m join public.conversations c on c.id=m.conversation_id where m.id=p_message_id and m.conversation_id=p_conversation_id and m.deleted_at is null;
 if v_sender is null then raise exception 'message_not_found'; end if;
 if v_type not in ('group','channel') then raise exception 'invalid_conversation_type'; end if;
 if v_sender<>auth.uid() and not private.has_conversation_permission(p_conversation_id,'DELETE_ANY_MESSAGE'::public.conversation_permission_v2,auth.uid()) then raise exception using errcode='42501',message='delete_any_message_not_permitted'; end if;
 update public.messages set deleted_at=now(),body=null where id=p_message_id and conversation_id=p_conversation_id;
 insert into public.group_audit_logs(conversation_id,actor_id,action,target_user_id,details) values(p_conversation_id,auth.uid(),'message_deleted',v_sender,jsonb_build_object('message_id',p_message_id));
 insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id,details) values(p_conversation_id,auth.uid(),'message_deleted',v_sender,jsonb_build_object('message_id',p_message_id));
end; $$;

create or replace function public.create_conversation_invite(p_conversation_id uuid,p_max_uses integer default 0,p_expires_at timestamptz default null,p_requires_approval boolean default false)
returns text language plpgsql security definer set search_path=public,private
as $$
declare v jsonb;
begin v:=public.create_secure_conversation_invite(p_conversation_id,p_expires_at,nullif(p_max_uses,0),p_requires_approval); return v->>'token'; end; $$;
create or replace function public.revoke_conversation_invite(p_conversation_id uuid)
returns void language plpgsql security definer set search_path=public,private
as $$
declare v_id uuid;
begin
 if not private.has_conversation_permission(p_conversation_id,'REVOKE_INVITE_LINK'::public.conversation_permission_v2,auth.uid()) then raise exception using errcode='42501',message='revoke_invite_not_permitted'; end if;
 for v_id in select id from public.conversation_invite_links where conversation_id=p_conversation_id and revoked_at is null loop perform public.revoke_secure_conversation_invite(v_id); end loop;
end; $$;
create or replace function public.join_conversation_by_invite(p_code text)
returns uuid language plpgsql security definer set search_path=public,private
as $$
declare v jsonb;
begin v:=public.join_conversation_with_invite(p_code); return (v->>'conversation_id')::uuid; end; $$;

create or replace function public.get_home_conversations()
returns table(conversation_id uuid,type text,title text,avatar_url text,description text,username text,is_public boolean,created_at timestamptz,peer jsonb,last_message jsonb,preview text,unread_count bigint)
language sql stable security definer set search_path=public
as $$
 select c.id,c.type,c.title,c.avatar_url,c.description,c.username,c.is_public,c.created_at,
  case when c.type='direct' then (select jsonb_build_object('id',p.id,'username',p.username,'display_name',p.display_name,'avatar_url',p.avatar_url,'bio',p.bio,'is_online',p.is_online,'last_seen',p.last_seen,'is_verified',p.is_verified,'created_at',p.created_at,'joined_at',p.joined_at)
   from public.profiles p where p.id=(select cm2.user_id from public.conversation_members cm2 where cm2.conversation_id=c.id and cm2.user_id<>auth.uid() limit 1)) else null end,
  case when lm.id is null then null else jsonb_build_object('id',lm.id,'sender_id',lm.sender_id,'body',lm.body,'message_type',lm.message_type,'created_at',lm.created_at,'read_at',lm.read_at) end,
  (case when exists(select 1 from public.chat_mutes mute where mute.user_id=auth.uid() and mute.conversation_id=c.id and (mute.muted_until is null or mute.muted_until>now())) then '🔕 ' else '' end) ||
  case when lm.id is null then 'هنوز پیامی ارسال نشده' when nullif(trim(coalesce(lm.body,'')),'') is not null then lm.body when lm.message_type='image' then '📷 تصویر' when lm.message_type='video' then '🎬 ویدیو' when lm.message_type='audio' then '🎙️ پیام صوتی' when lm.message_type='file' then '📎 فایل' else 'پیام' end,
  (select count(*) from public.messages um where um.conversation_id=c.id and um.sender_id<>auth.uid() and um.read_at is null)
 from public.conversation_members me join public.conversations c on c.id=me.conversation_id
 left join lateral (select m.id,m.sender_id,m.body,m.message_type,m.created_at,m.read_at from public.messages m where m.conversation_id=c.id order by m.created_at desc limit 1) lm on true
 where me.user_id=auth.uid() order by coalesce(lm.created_at,c.created_at) desc;
$$;

revoke all on function public.conversation_actor_role(uuid,uuid),public.has_conversation_permission(uuid,text,uuid),
 public.get_conversation_access(uuid),public.get_conversation_permission_matrix(uuid),public.set_conversation_role_permission(uuid,text,text,boolean),
 public.update_conversation_security_settings(uuid,public.conversation_actor_scope,public.conversation_actor_scope,public.conversation_actor_scope,public.conversation_actor_scope,public.conversation_actor_scope,boolean,public.conversation_actor_scope,boolean,public.conversation_actor_scope),
 public.get_active_conversation_invite(uuid),public.create_secure_conversation_invite(uuid,timestamptz,integer,boolean),public.revoke_secure_conversation_invite(uuid),public.revoke_all_conversation_invites(uuid),
 public.join_conversation_with_invite(text),public.review_conversation_join_request(uuid,boolean),public.list_conversation_join_requests(uuid),
 public.add_group_members(uuid,uuid[]),public.add_channel_subscribers(uuid,uuid[]),public.add_group_member(uuid,uuid),public.remove_group_member(uuid,uuid),
 public.update_group_settings(uuid,text,text,text,boolean,text,boolean,boolean,boolean,integer,boolean),public.set_group_permissions(uuid,boolean,boolean),
 public.set_group_member_role(uuid,uuid,text),public.pin_group_message(uuid,uuid),public.ban_group_member(uuid,uuid,text),
 public.restrict_group_member(uuid,uuid,boolean,boolean,boolean,timestamptz),public.delete_group_message_for_everyone(uuid,uuid),
 public.create_conversation_invite(uuid,integer,timestamptz,boolean),public.revoke_conversation_invite(uuid),public.join_conversation_by_invite(text),
 public.get_home_conversations() from public,anon;
grant execute on function public.conversation_actor_role(uuid,uuid),public.has_conversation_permission(uuid,text,uuid),
 public.get_conversation_access(uuid),public.get_conversation_permission_matrix(uuid),public.set_conversation_role_permission(uuid,text,text,boolean),
 public.update_conversation_security_settings(uuid,public.conversation_actor_scope,public.conversation_actor_scope,public.conversation_actor_scope,public.conversation_actor_scope,public.conversation_actor_scope,boolean,public.conversation_actor_scope,boolean,public.conversation_actor_scope),
 public.get_active_conversation_invite(uuid),public.create_secure_conversation_invite(uuid,timestamptz,integer,boolean),public.revoke_secure_conversation_invite(uuid),public.revoke_all_conversation_invites(uuid),
 public.join_conversation_with_invite(text),public.review_conversation_join_request(uuid,boolean),public.list_conversation_join_requests(uuid),
 public.add_group_members(uuid,uuid[]),public.add_channel_subscribers(uuid,uuid[]),public.add_group_member(uuid,uuid),public.remove_group_member(uuid,uuid),
 public.update_group_settings(uuid,text,text,text,boolean,text,boolean,boolean,boolean,integer,boolean),public.set_group_permissions(uuid,boolean,boolean),
 public.set_group_member_role(uuid,uuid,text),public.pin_group_message(uuid,uuid),public.ban_group_member(uuid,uuid,text),
 public.restrict_group_member(uuid,uuid,boolean,boolean,boolean,timestamptz),public.delete_group_message_for_everyone(uuid,uuid),
 public.create_conversation_invite(uuid,integer,timestamptz,boolean),public.revoke_conversation_invite(uuid),public.join_conversation_by_invite(text),
 public.get_home_conversations() to authenticated;
grant execute on function private.has_conversation_permission(uuid,public.conversation_permission_v2,uuid) to authenticated;

alter table public.conversation_role_permissions drop constraint if exists conversation_role_permissions_role_check;
alter table public.conversation_role_permissions add constraint conversation_role_permissions_role_check
 check(role in ('owner','admin','moderator','member','subscriber'));
