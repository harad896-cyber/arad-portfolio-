
alter table public.conversation_admins drop constraint if exists conversation_admins_role_check;
alter table public.conversation_admins add constraint conversation_admins_role_check check(role in ('owner','admin','moderator'));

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
 if v_type='channel' and p_permission in ('SEND_MESSAGE','SEND_MEDIA','ADD_MEMBER','CREATE_INVITE_LINK','REVOKE_INVITE_LINK','PIN_MESSAGE','DELETE_ANY_MESSAGE','EDIT_GROUP_INFO') then return v_role in ('owner','admin'); end if;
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
 select o.allowed into v_allowed from public.conversation_permission_overrides o where o.conversation_id=p_conversation_id and o.user_id=p_user_id and o.permission=p_permission;
 if found then return v_allowed; end if;
 select rp.enabled into v_allowed from public.conversation_role_permissions rp where rp.conversation_id=p_conversation_id and rp.role=v_role and rp.permission_key=v_key;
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

create or replace function private.set_channel_member_role_impl(p_conversation_id uuid,p_user_id uuid,p_role text)
returns boolean language plpgsql security definer set search_path=pg_catalog,public,private
as $$
declare v_actor uuid:=auth.uid(); v_type text; v_creator uuid;
begin
 if v_actor is null then raise exception using errcode='42501',message='not_authenticated'; end if;
 if p_role is null or p_role not in ('admin','moderator','subscriber') then raise exception 'invalid_channel_role'; end if;
 select c.type,c.created_by into v_type,v_creator from public.conversations c where c.id=p_conversation_id for update;
 if not found or v_type<>'channel' then raise exception 'not_channel'; end if;
 if v_creator is distinct from v_actor then raise exception using errcode='42501',message='only_owner_can_manage_channel_roles'; end if;
 if p_user_id is null or p_user_id=v_creator then raise exception 'cannot_change_channel_owner'; end if;
 update public.conversation_members set role='subscriber' where conversation_id=p_conversation_id and user_id=p_user_id;
 if not found then raise exception 'subscriber_not_found'; end if;
 if p_role in ('admin','moderator') then
  insert into public.conversation_admins(conversation_id,user_id,role) values(p_conversation_id,p_user_id,p_role)
  on conflict(conversation_id,user_id) do update set role=excluded.role;
 else
  delete from public.conversation_admins where conversation_id=p_conversation_id and user_id=p_user_id;
 end if;
 insert into public.group_audit_logs(conversation_id,actor_id,action,target_user_id,details)
 values(p_conversation_id,v_actor,'channel_role_changed',p_user_id,jsonb_build_object('role',p_role));
 insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id,details)
 values(p_conversation_id,v_actor,'channel_role_changed',p_user_id,jsonb_build_object('role',p_role));
 return true;
end; $$;


-- Moderators may receive MUTE_MEMBER and BAN_MEMBER in channels; publishing,
-- pinning, inviting, and editing channel metadata remain owner/admin-only.
create or replace function public.set_conversation_role_permission(p_conversation_id uuid,p_role text,p_permission text,p_enabled boolean)
returns void language plpgsql security definer set search_path=public,private
as $$
declare v_type text;
begin
 if public.conversation_actor_role(p_conversation_id,auth.uid()) not in ('owner','admin') then raise exception using errcode='42501',message='permission_denied'; end if;
 select type into v_type from public.conversations where id=p_conversation_id;
 if p_role not in ('admin','moderator','member','subscriber') then raise exception 'invalid_role'; end if;
 if p_role='admin' and public.conversation_actor_role(p_conversation_id,auth.uid())<>'owner' then raise exception using errcode='42501',message='only_owner_can_change_admin_permissions'; end if;
 if v_type='channel' and p_role<>'admin' and p_permission in ('send_messages','send_media','add_members','create_invite_link','revoke_invite_link','pin_messages','delete_messages','edit_group_info','approve_join') then
  raise exception using errcode='42501',message='channel_admin_permission_only';
 end if;
 if p_permission='delete_messages' and p_role not in ('admin','owner') then raise exception using errcode='42501',message='delete_any_message_admin_only'; end if;
 if p_permission not in ('send_messages','send_media','add_members','remove_members','create_invite_link','revoke_invite_link','pin_messages','delete_messages','edit_group_info','mention_all','mute_members','ban_members','approve_join','view_members','react','comment') then raise exception 'invalid_permission'; end if;
 insert into public.conversation_role_permissions(conversation_id,role,permission_key,enabled,updated_by,updated_at)
 values(p_conversation_id,p_role,p_permission,p_enabled,auth.uid(),now())
 on conflict(conversation_id,role,permission_key) do update set enabled=excluded.enabled,updated_by=auth.uid(),updated_at=now();
 insert into public.conversation_security_audit(conversation_id,actor_id,action,details)
 values(p_conversation_id,auth.uid(),'role_permission_changed',jsonb_build_object('role',p_role,'permission',p_permission,'enabled',p_enabled));
end; $$;


-- Channel admins retain the default ability to mute and ban subscribers.
-- Moderators receive these capabilities only when explicitly granted in the role matrix.
create or replace function private.default_role_permission(p_type text,p_role text,p_permission text,p_settings public.conversation_settings)
returns boolean language plpgsql immutable
as $$
begin
 if p_role='owner' then return true; end if;
 if p_type='channel' then
  if p_permission in ('send_messages','send_media','add_members','remove_members','create_invite_link','revoke_invite_link','pin_messages','delete_messages','edit_group_info','approve_join') then return p_role='admin'; end if;
  if p_permission in ('mute_members','ban_members') then return p_role='admin'; end if;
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


-- PostgREST maps PT429 to HTTP 429 Too Many Requests.
create or replace function private.consume_conversation_rate_limit(p_conversation_id uuid,p_action text,p_limit integer,p_window_seconds integer)
returns void language plpgsql security definer set search_path=public,private
as $$
declare v_count integer; v_uid uuid:=auth.uid();
begin
 if v_uid is null then raise exception using errcode='42501',message='not_authenticated'; end if;
 if p_limit<1 or p_window_seconds<1 then raise exception 'invalid_rate_limit'; end if;
 insert into public.conversation_action_limits(actor_id,conversation_id,action,window_started_at,use_count)
 values(v_uid,p_conversation_id,p_action,now(),1)
 on conflict(actor_id,conversation_id,action) do update set
  window_started_at=case when conversation_action_limits.window_started_at<=now()-make_interval(secs=>p_window_seconds) then now() else conversation_action_limits.window_started_at end,
  use_count=case when conversation_action_limits.window_started_at<=now()-make_interval(secs=>p_window_seconds) then 1 else conversation_action_limits.use_count+1 end
 returning use_count into v_count;
 if v_count>p_limit then raise exception using errcode='PT429',message='rate_limit_exceeded'; end if;
end; $$;


-- A moderator may remove subscribers only when BAN_MEMBER is granted; channel staff
-- and the owner remain protected from moderator removal.
create or replace function private.remove_channel_subscriber_impl(p_conversation_id uuid,p_user_id uuid)
returns boolean language plpgsql security definer set search_path=pg_catalog,public,private
as $$
declare v_actor uuid:=auth.uid(); v_creator uuid; v_role text;
begin
 if v_actor is null then raise exception using errcode='42501',message='not_authenticated'; end if;
 select c.created_by into v_creator from public.conversations c where c.id=p_conversation_id and c.type='channel' for update;
 if not found then raise exception 'not_channel'; end if;
 if not private.has_conversation_permission(p_conversation_id,'BAN_MEMBER'::public.conversation_permission_v2,v_actor) then
  raise exception using errcode='42501',message='ban_member_not_permitted';
 end if;
 if p_user_id is null or p_user_id=v_creator then raise exception 'cannot_remove_channel_owner'; end if;
 select ca.role into v_role from public.conversation_admins ca where ca.conversation_id=p_conversation_id and ca.user_id=p_user_id limit 1;
 if v_role in ('owner','admin','moderator') and v_actor<>v_creator then
  raise exception using errcode='42501',message='only_owner_can_remove_channel_staff';
 end if;
 delete from public.conversation_admins where conversation_id=p_conversation_id and user_id=p_user_id;
 delete from public.conversation_members where conversation_id=p_conversation_id and user_id=p_user_id;
 if not found then raise exception 'subscriber_not_found'; end if;
 insert into public.group_audit_logs(conversation_id,actor_id,action,target_user_id) values(p_conversation_id,v_actor,'channel_subscriber_removed',p_user_id);
 insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id) values(p_conversation_id,v_actor,'channel_subscriber_removed',p_user_id);
 return true;
end; $$;


-- Final role matrix rules: channel moderators may be granted moderation powers,
-- but publishing, member addition, invitations, pinning and channel metadata stay admin-only.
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
 if v_type='channel' and p_permission in ('SEND_MESSAGE','SEND_MEDIA','ADD_MEMBER','CREATE_INVITE_LINK','REVOKE_INVITE_LINK','PIN_MESSAGE','DELETE_ANY_MESSAGE','EDIT_GROUP_INFO') then return v_role in ('owner','admin'); end if;
 if p_permission='DELETE_ANY_MESSAGE' then return v_role in ('owner','admin'); end if;
 if p_permission='VIEW_MEMBERS' then return true; end if;
 if p_permission='REACT' then
  if not coalesce(v_settings.allow_reactions,false) then return false; end if;
  if v_settings.who_can_react='owner_only' and v_role<>'owner' then return false; end if;
  if v_settings.who_can_react='admins_only' and v_role not in ('owner','admin') then return false; end if;
 end if;
 if p_permission='COMMENT' then
  if v_type<>'channel' or not coalesce(v_settings.comments_enabled,false) then return false; end if;
  if v_settings.who_can_comment='owner_only' and v_role<>'owner' then return false; end if;
  if v_settings.who_can_comment='admins_only' and v_role not in ('owner','admin') then return false; end if;
 end if;
 select o.allowed into v_allowed from public.conversation_permission_overrides o where o.conversation_id=p_conversation_id and o.user_id=p_user_id and o.permission=p_permission;
 if found then return v_allowed; end if;
 select rp.enabled into v_allowed from public.conversation_role_permissions rp where rp.conversation_id=p_conversation_id and rp.role=v_role and rp.permission_key=v_key;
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

create or replace function public.get_conversation_permission_matrix(p_conversation_id uuid)
returns table(role text,permission_key text,enabled boolean)
language plpgsql stable security definer set search_path=public,private
as $$
declare v_type text; v_settings public.conversation_settings%rowtype; v_actor_role text; v_role text; v_permission text; v_value boolean;
begin
 v_actor_role:=public.conversation_actor_role(p_conversation_id,auth.uid());
 if v_actor_role is null or v_actor_role not in ('owner','admin') then raise exception using errcode='42501',message='permission_denied'; end if;
 select c.type into v_type from public.conversations c where c.id=p_conversation_id;
 if v_type not in ('group','channel') then raise exception 'conversation_not_found'; end if;
 select cs.* into v_settings from public.conversation_settings cs where cs.conversation_id=p_conversation_id;
 for v_role in select unnest(case when v_type='group' then array['admin','moderator','member'] else array['admin','moderator','subscriber'] end) loop
  for v_permission in select unnest(array['send_messages','send_media','add_members','remove_members','create_invite_link','revoke_invite_link','pin_messages','delete_messages','edit_group_info','mention_all','mute_members','ban_members','approve_join','view_members','react','comment']) loop
   select rp.enabled into v_value from public.conversation_role_permissions rp where rp.conversation_id=p_conversation_id and rp.role=v_role and rp.permission_key=v_permission;
   if not found then v_value:=private.default_role_permission(v_type,v_role,v_permission,v_settings); end if;
   if v_type='channel' and v_role<>'admin' and v_permission in ('send_messages','send_media','add_members','remove_members','create_invite_link','revoke_invite_link','pin_messages','delete_messages','edit_group_info','approve_join') then v_value:=false; end if;
   if v_permission='delete_messages' and v_role<>'admin' then v_value:=false; end if;
   return query select v_role,v_permission,coalesce(v_value,false);
  end loop;
 end loop;
end; $$;

create or replace function public.set_conversation_role_permission(p_conversation_id uuid,p_role text,p_permission text,p_enabled boolean)
returns void language plpgsql security definer set search_path=public,private
as $$
declare v_type text; v_actor_role text;
begin
 if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
 v_actor_role:=public.conversation_actor_role(p_conversation_id,auth.uid());
 if v_actor_role not in ('owner','admin') then raise exception using errcode='42501',message='permission_denied'; end if;
 select type into v_type from public.conversations where id=p_conversation_id;
 if v_type not in ('group','channel') then raise exception 'conversation_not_found'; end if;
 if p_role not in ('admin','moderator','member','subscriber') then raise exception 'invalid_role'; end if;
 if (v_type='group' and p_role='subscriber') or (v_type='channel' and p_role='member') then raise exception using errcode='22023',message='role_not_valid_for_conversation_type'; end if;
 if p_role='admin' and v_actor_role<>'owner' then raise exception using errcode='42501',message='only_owner_can_change_admin_permissions'; end if;
 if v_type='channel' and p_role<>'admin' and p_permission in ('send_messages','send_media','add_members','remove_members','create_invite_link','revoke_invite_link','pin_messages','delete_messages','edit_group_info','approve_join') then
  raise exception using errcode='42501',message='channel_admin_permission_only';
 end if;
 if p_permission='delete_messages' and p_role<>'admin' then raise exception using errcode='42501',message='delete_any_message_admin_only'; end if;
 if p_permission not in ('send_messages','send_media','add_members','remove_members','create_invite_link','revoke_invite_link','pin_messages','delete_messages','edit_group_info','mention_all','mute_members','ban_members','approve_join','view_members','react','comment') then raise exception 'invalid_permission'; end if;
 insert into public.conversation_role_permissions(conversation_id,role,permission_key,enabled,updated_by,updated_at)
 values(p_conversation_id,p_role,p_permission,p_enabled,auth.uid(),now())
 on conflict(conversation_id,role,permission_key) do update set enabled=excluded.enabled,updated_by=auth.uid(),updated_at=now();
 insert into public.conversation_security_audit(conversation_id,actor_id,action,details)
 values(p_conversation_id,auth.uid(),'role_permission_changed',jsonb_build_object('role',p_role,'permission',p_permission,'enabled',p_enabled,'conversation_type',v_type));
end; $$;


-- The single-member API follows the same permission, ban and rate-limit checks
-- as the batch group/channel member APIs.
create or replace function public.add_conversation_member(p_conversation_id uuid,p_user_id uuid)
returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_type text; v_rows integer;
begin
 if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
 if p_user_id is null or p_user_id=auth.uid() then raise exception 'invalid_target_user'; end if;
 if not private.has_conversation_permission(p_conversation_id,'ADD_MEMBER'::public.conversation_permission_v2,auth.uid()) then
  raise exception using errcode='42501',message='add_member_not_permitted';
 end if;
 select c.type into v_type from public.conversations c where c.id=p_conversation_id for update;
 if v_type not in ('group','channel') then raise exception 'conversation_not_found'; end if;
 if not exists(select 1 from public.profiles p where p.id=p_user_id) then raise exception 'user_not_found'; end if;
 if exists(select 1 from public.group_banned_members b where b.conversation_id=p_conversation_id and b.user_id=p_user_id) then
  raise exception using errcode='42501',message='target_user_banned';
 end if;
 perform private.consume_conversation_rate_limit(p_conversation_id,'add_member',20,3600);
 insert into public.conversation_members(conversation_id,user_id,role)
 values(p_conversation_id,p_user_id,case when v_type='channel' then 'subscriber' else 'member' end)
 on conflict(conversation_id,user_id) do nothing;
 get diagnostics v_rows=row_count;
 if v_rows>0 then
  insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id,details)
  values(p_conversation_id,auth.uid(),'member_added',p_user_id,jsonb_build_object('type',v_type));
  insert into public.group_audit_logs(conversation_id,actor_id,action,target_user_id)
  values(p_conversation_id,auth.uid(),'member_added',p_user_id);
 end if;
 return jsonb_build_object('status',case when v_rows>0 then 'added' else 'already_member' end,'type',v_type);
end; $$;


-- Mute restrictions are enforced by the message insert trigger, not just displayed in the UI.
create or replace function private.enforce_conversation_message_rate_limit()
returns trigger language plpgsql security definer set search_path=public,private
as $$
declare v_permission public.conversation_permission_v2; v_type text; v_restriction public.group_member_restrictions%rowtype;
begin
 if auth.uid() is null or new.sender_id<>auth.uid() then raise exception using errcode='42501',message='not_authenticated'; end if;
 select type into v_type from public.conversations where id=new.conversation_id;
 v_permission:=case when lower(coalesce(new.message_type,'text')) in ('text','system') then 'SEND_MESSAGE'::public.conversation_permission_v2 else 'SEND_MEDIA'::public.conversation_permission_v2 end;
 if v_type in ('group','channel') and not private.has_conversation_permission(new.conversation_id,v_permission,new.sender_id) then raise exception using errcode='42501',message='send_message_not_permitted'; end if;
 if v_type in ('group','channel') then
  select * into v_restriction from public.group_member_restrictions r where r.conversation_id=new.conversation_id and r.user_id=new.sender_id and (r.expires_at is null or r.expires_at>now()) limit 1;
  if found then
   if v_permission='SEND_MESSAGE' and not v_restriction.can_send_messages then raise exception using errcode='42501',message='member_muted_from_text'; end if;
   if v_permission='SEND_MEDIA' and not v_restriction.can_send_media then raise exception using errcode='42501',message='member_muted_from_media'; end if;
   if not v_restriction.can_send_links and coalesce(new.body,'') ~* '(https?://|www[.])' then raise exception using errcode='42501',message='member_link_sharing_restricted'; end if;
  end if;
 end if;
 if v_permission='SEND_MESSAGE' then perform private.consume_conversation_rate_limit(new.conversation_id,'send_message',20,10);
 else perform private.consume_conversation_rate_limit(new.conversation_id,'send_media',8,60); end if;
 return new;
end; $$;

create or replace function public.restrict_group_member(p_conversation_id uuid,p_user_id uuid,p_can_send_messages boolean,p_can_send_media boolean,p_can_send_links boolean,p_expires_at timestamptz)
returns void language plpgsql security definer set search_path=public,private
as $$
declare v_actor_role text; v_target_role text;
begin
 if not private.has_conversation_permission(p_conversation_id,'MUTE_MEMBER'::public.conversation_permission_v2,auth.uid()) then raise exception using errcode='42501',message='mute_member_not_permitted'; end if;
 if p_expires_at is not null and (p_expires_at<=now() or p_expires_at>now()+interval '1 year') then raise exception 'invalid_restriction_expiry'; end if;
 if not exists(select 1 from public.conversation_members where conversation_id=p_conversation_id and user_id=p_user_id) then raise exception 'member_not_found'; end if;
 v_actor_role:=public.conversation_actor_role(p_conversation_id,auth.uid());
 v_target_role:=public.conversation_actor_role(p_conversation_id,p_user_id);
 if v_target_role in ('owner','admin','moderator') and v_actor_role<>'owner' then raise exception using errcode='42501',message='only_owner_can_restrict_channel_staff'; end if;
 perform private.consume_conversation_rate_limit(p_conversation_id,'mute_member',20,3600);
 insert into public.group_member_restrictions(conversation_id,user_id,can_send_messages,can_send_media,can_send_links,expires_at,created_at)
 values(p_conversation_id,p_user_id,coalesce(p_can_send_messages,true),coalesce(p_can_send_media,true),coalesce(p_can_send_links,true),p_expires_at,now())
 on conflict(conversation_id,user_id) do update set can_send_messages=excluded.can_send_messages,can_send_media=excluded.can_send_media,can_send_links=excluded.can_send_links,expires_at=excluded.expires_at,created_at=now();
 insert into public.group_audit_logs(conversation_id,actor_id,action,target_user_id,details)
 values(p_conversation_id,auth.uid(),'member_restricted',p_user_id,jsonb_build_object('can_send_messages',p_can_send_messages,'can_send_media',p_can_send_media,'can_send_links',p_can_send_links,'expires_at',p_expires_at));
 insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id,details)
 values(p_conversation_id,auth.uid(),'member_restricted',p_user_id,jsonb_build_object('can_send_messages',p_can_send_messages,'can_send_media',p_can_send_media,'can_send_links',p_can_send_links,'expires_at',p_expires_at));
end; $$;

create or replace function public.set_conversation_member_mute(p_conversation_id uuid,p_user_id uuid,p_muted boolean,p_expires_at timestamptz default null)
returns void language plpgsql security definer set search_path=public,private
as $$
begin
 if p_muted then perform public.restrict_group_member(p_conversation_id,p_user_id,false,false,false,p_expires_at);
 else perform public.restrict_group_member(p_conversation_id,p_user_id,true,true,true,now()); end if;
end; $$;

create or replace function public.list_conversation_member_restrictions(p_conversation_id uuid)
returns table(user_id uuid,muted boolean,can_send_messages boolean,can_send_media boolean,can_send_links boolean,expires_at timestamptz)
language plpgsql stable security definer set search_path=public,private
as $$
begin
 if not private.has_conversation_permission(p_conversation_id,'MUTE_MEMBER'::public.conversation_permission_v2,auth.uid()) then raise exception using errcode='42501',message='mute_member_not_permitted'; end if;
 return query select r.user_id,(not r.can_send_messages or not r.can_send_media or not r.can_send_links),r.can_send_messages,r.can_send_media,r.can_send_links,r.expires_at
 from public.group_member_restrictions r join public.conversation_members m on m.conversation_id=r.conversation_id and m.user_id=r.user_id
 where r.conversation_id=p_conversation_id and (r.expires_at is null or r.expires_at>now()) order by r.created_at desc;
end; $$;
revoke all on function public.set_conversation_member_mute(uuid,uuid,boolean,timestamptz),public.list_conversation_member_restrictions(uuid) from public,anon;
grant execute on function public.set_conversation_member_mute(uuid,uuid,boolean,timestamptz),public.list_conversation_member_restrictions(uuid) to authenticated;


create or replace function public.set_conversation_member_mute(p_conversation_id uuid,p_user_id uuid,p_muted boolean,p_expires_at timestamptz default null)
returns void language plpgsql security definer set search_path=public,private
as $$
declare v_actor_role text; v_target_role text;
begin
 if not private.has_conversation_permission(p_conversation_id,'MUTE_MEMBER'::public.conversation_permission_v2,auth.uid()) then raise exception using errcode='42501',message='mute_member_not_permitted'; end if;
 if not exists(select 1 from public.conversation_members where conversation_id=p_conversation_id and user_id=p_user_id) then raise exception 'member_not_found'; end if;
 v_actor_role:=public.conversation_actor_role(p_conversation_id,auth.uid());
 v_target_role:=public.conversation_actor_role(p_conversation_id,p_user_id);
 if v_target_role in ('owner','admin','moderator') and v_actor_role<>'owner' then raise exception using errcode='42501',message='only_owner_can_restrict_channel_staff'; end if;
 if p_muted then
  perform public.restrict_group_member(p_conversation_id,p_user_id,false,false,false,p_expires_at);
 else
  delete from public.group_member_restrictions where conversation_id=p_conversation_id and user_id=p_user_id;
  insert into public.group_audit_logs(conversation_id,actor_id,action,target_user_id) values(p_conversation_id,auth.uid(),'member_unmuted',p_user_id);
  insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id) values(p_conversation_id,auth.uid(),'member_unmuted',p_user_id);
 end if;
end; $$;


-- Keep the role matrix display consistent with the server's reaction/comment scopes.
create or replace function private.default_role_permission(p_type text,p_role text,p_permission text,p_settings public.conversation_settings)
returns boolean language plpgsql immutable
as $$
begin
 if p_role='owner' then return true; end if;
 if p_type='channel' then
  if p_permission in ('send_messages','send_media','add_members','remove_members','create_invite_link','revoke_invite_link','pin_messages','delete_messages','edit_group_info','approve_join') then return p_role='admin'; end if;
  if p_permission in ('mute_members','ban_members') then return p_role='admin'; end if;
  if p_permission='view_members' then return p_role in ('admin','moderator','subscriber'); end if;
  if p_permission='react' then return coalesce(p_settings.allow_reactions,false) and (p_settings.who_can_react='all_members' or (p_settings.who_can_react='admins_only' and p_role='admin')); end if;
  if p_permission='comment' then return coalesce(p_settings.comments_enabled,false) and (p_settings.who_can_comment='all_members' or (p_settings.who_can_comment='admins_only' and p_role='admin')); end if;
  return false;
 end if;
 if p_type='group' then
  if p_permission in ('send_messages','send_media') then return p_settings.who_can_send_messages='all_members' or p_role in ('admin','owner'); end if;
  if p_permission='add_members' then return p_settings.who_can_add_members='all_members' or p_role in ('admin','owner'); end if;
  if p_permission='create_invite_link' then return p_settings.who_can_create_invite_link='all_members' or p_role in ('admin','owner'); end if;
  if p_permission='pin_messages' then return p_settings.who_can_pin='all_members' or p_role in ('admin','owner'); end if;
  if p_permission='edit_group_info' then return p_settings.who_can_edit_info='all_members' or p_role in ('admin','owner'); end if;
  if p_permission='view_members' then return true; end if;
  if p_permission='react' then return coalesce(p_settings.allow_reactions,false) and (p_settings.who_can_react='all_members' or (p_settings.who_can_react='admins_only' and p_role in ('admin','owner'))); end if;
  if p_permission='comment' then return false; end if;
  if p_permission='delete_messages' then return p_role in ('admin','owner'); end if;
  if p_permission in ('remove_members','ban_members','mute_members','revoke_invite_link','approve_join') then return p_role in ('admin','owner'); end if;
  if p_permission='mention_all' then return p_role in ('admin','owner','moderator'); end if;
 end if;
 return false;
end; $$;
