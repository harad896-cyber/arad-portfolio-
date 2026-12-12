-- Preserve exact permission identifiers and enforce owner-only removal of channel staff.
create or replace function public.has_conversation_permission(
 p_conversation_id uuid,p_permission text,p_user_id uuid default auth.uid()
) returns boolean language plpgsql stable security definer set search_path='public','private'
as $$
declare v_type text; v_role text; v_mode text; v_settings public.conversation_settings%rowtype; v_enabled boolean; v_enum public.conversation_permission_v2; v_key text;
begin
 if p_user_id is null then return false; end if;
 v_role:=public.conversation_actor_role(p_conversation_id,p_user_id);
 if v_role is null then return false; end if;
 select type,channel_mode into v_type,v_mode from public.conversations where id=p_conversation_id;
 if v_type not in ('group','channel') then return false; end if;

 if v_type='group' then
  if v_role not in ('owner','admin','member','moderator') then return false; end if;
  if p_permission in ('create_invite_link','revoke_invite_link','change_role','lock_group') and v_role not in ('owner','admin') then return false; end if;
  if p_permission='delete_group' and v_role<>'owner' then return false; end if;
  if p_permission in ('remove_member','remove_members','ban_members','mute_member','mute_members','delete_others_messages','delete_messages','mention_all','approve_join') and v_role not in ('owner','admin','moderator') then return false; end if;
 else
  if v_role not in ('owner','admin','publisher','moderator','subscriber') then return false; end if;
  if p_permission in ('send_messages','send_media','send_stickers','send_stickers_gifs','edit_own_message') and v_role not in ('owner','admin','publisher','moderator') then return false; end if;
  if p_permission in ('add_admin','remove_admin','cross_post','delete_channel') and v_role<>'owner' then return false; end if;
  if p_permission in ('create_invite_link','revoke_invite_link','pin_messages','delete_others_messages','delete_messages','toggle_comments','edit_channel_info','edit_group_info','add_members','remove_members') and v_role not in ('owner','admin') then return false; end if;
  if p_permission in ('send_messages','send_media','send_stickers','send_stickers_gifs') and v_role='subscriber' then return false; end if;
  if p_permission='comment' and coalesce(v_mode,'one_way')<>'two_way' then return false; end if;
 end if;

 if v_type='group' then select enabled into v_enabled from public.group_settings where chat_id=p_conversation_id and permission_code=p_permission;
 else select enabled into v_enabled from public.channel_settings where chat_id=p_conversation_id and permission_code=p_permission; end if;
 if found and not coalesce(v_enabled,false) then return false; end if;
 select * into v_settings from public.conversation_settings where conversation_id=p_conversation_id;
 if not found then return false; end if;

 if p_permission='delete_group' then return v_type='group' and v_role='owner'; end if;
 if p_permission in ('change_role','lock_group') then return v_type='group' and v_role in ('owner','admin'); end if;
 if p_permission in ('add_admin','remove_admin','cross_post','delete_channel') then return v_role='owner'; end if;
 if p_permission='toggle_comments' then return v_type='channel' and v_role in ('owner','admin'); end if;
 if p_permission='mute_channel' then return v_type='channel'; end if;
 if p_permission in ('leave_group','leave_channel') then return true; end if;
 if p_permission='approve_join' then return v_role in ('owner','admin'); end if;
 if p_permission='mention_all' then return v_type='group' and v_role in ('owner','admin','moderator'); end if;
 if p_permission='react' and not coalesce(v_settings.allow_reactions,false) then return false; end if;
 if p_permission='comment' and (v_type<>'channel' or not coalesce(v_settings.comments_enabled,false)) then return false; end if;

 -- Check the exact current contract key first (send_stickers, mute_member, etc.).
 select rp.enabled into v_enabled from public.conversation_role_permissions rp
 where rp.conversation_id=p_conversation_id and rp.role=v_role and rp.permission_key=p_permission;
 if found then return coalesce(v_enabled,false); end if;

 v_key:=case p_permission
  when 'send_stickers' then 'send_stickers_gifs'
  when 'delete_others_messages' then 'delete_messages'
  when 'mute_member' then 'mute_members'
  when 'remove_member' then 'remove_members'
  when 'edit_channel_info' then 'edit_group_info'
  else p_permission end;
 select rp.enabled into v_enabled from public.conversation_role_permissions rp
 where rp.conversation_id=p_conversation_id and rp.role=v_role and rp.permission_key=v_key;
 if found then return coalesce(v_enabled,false); end if;

 v_enum:=case v_key
  when 'send_messages' then 'SEND_MESSAGE'::public.conversation_permission_v2
  when 'send_media' then 'SEND_MEDIA'::public.conversation_permission_v2
  when 'add_members' then 'ADD_MEMBER'::public.conversation_permission_v2
  when 'create_invite_link' then 'CREATE_INVITE_LINK'::public.conversation_permission_v2
  when 'revoke_invite_link' then 'REVOKE_INVITE_LINK'::public.conversation_permission_v2
  when 'pin_messages' then 'PIN_MESSAGE'::public.conversation_permission_v2
  when 'delete_messages' then 'DELETE_ANY_MESSAGE'::public.conversation_permission_v2
  when 'edit_group_info' then 'EDIT_GROUP_INFO'::public.conversation_permission_v2
  when 'mute_members' then 'MUTE_MEMBER'::public.conversation_permission_v2
  when 'ban_members' then 'BAN_MEMBER'::public.conversation_permission_v2
  when 'view_members' then 'VIEW_MEMBERS'::public.conversation_permission_v2
  when 'react' then 'REACT'::public.conversation_permission_v2
  when 'comment' then 'COMMENT'::public.conversation_permission_v2
  else null end;
 if v_enum is not null then return private.has_conversation_permission(p_conversation_id,v_enum,p_user_id); end if;
 return private.default_role_permission(v_type,v_role,v_key,v_settings);
end;
$$;

create or replace function private.set_channel_member_role_impl(p_conversation_id uuid,p_user_id uuid,p_role text)
returns boolean language plpgsql security definer set search_path='pg_catalog','public','private'
as $$
declare v_actor uuid:=auth.uid(); v_creator uuid; v_type text; v_actor_role text; v_target_role text;
begin
 if v_actor is null then raise exception using errcode='42501',message='not_authenticated'; end if;
 if p_role not in ('admin','publisher','moderator','subscriber') then raise exception using errcode='22023',message='invalid_channel_role'; end if;
 select type,created_by into v_type,v_creator from public.conversations where id=p_conversation_id for update;
 if not found or v_type<>'channel' then raise exception using errcode='22023',message='not_channel'; end if;
 v_actor_role:=public.conversation_actor_role(p_conversation_id,v_actor);
 select role into v_target_role from public.conversation_admins where conversation_id=p_conversation_id and user_id=p_user_id;
 if v_target_role='admin' and v_actor<>v_creator then
   raise exception using errcode='42501',message='only_owner_can_remove_channel_admin';
 end if;
 if p_role='admin' then
   if v_actor<>v_creator then raise exception using errcode='42501',message='only_owner_can_manage_channel_admins'; end if;
 elsif v_actor<>v_creator and v_actor_role<>'admin' then
   raise exception using errcode='42501',message='channel_role_change_not_permitted';
 end if;
 if p_user_id is null or p_user_id=v_creator then raise exception using errcode='22023',message='cannot_change_channel_owner'; end if;
 update public.conversation_members set role='subscriber' where conversation_id=p_conversation_id and user_id=p_user_id;
 if not found then raise exception using errcode='P0002',message='subscriber_not_found'; end if;
 if p_role in ('admin','publisher','moderator') then
   insert into public.conversation_admins(conversation_id,user_id,role) values(p_conversation_id,p_user_id,p_role)
   on conflict(conversation_id,user_id) do update set role=excluded.role;
 else
   delete from public.conversation_admins where conversation_id=p_conversation_id and user_id=p_user_id;
 end if;
 insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id,details)
 values(p_conversation_id,v_actor,'channel_role_changed',p_user_id,jsonb_build_object('role',p_role));
 return true;
end;
$$;

create or replace function private.remove_channel_subscriber_impl(p_conversation_id uuid,p_user_id uuid)
returns boolean language plpgsql security definer set search_path='pg_catalog','public','private'
as $$
declare v_actor uuid:=auth.uid(); v_creator uuid; v_role text;
begin
 if v_actor is null then raise exception using errcode='42501',message='not_authenticated'; end if;
 select created_by into v_creator from public.conversations where id=p_conversation_id and type='channel' for update;
 if not found then raise exception 'not_channel'; end if;
 if not private.has_conversation_permission(p_conversation_id,'BAN_MEMBER'::public.conversation_permission_v2,v_actor) then
  raise exception using errcode='42501',message='ban_member_not_permitted';
 end if;
 if p_user_id is null or p_user_id=v_creator then raise exception 'cannot_remove_channel_owner'; end if;
 select ca.role into v_role from public.conversation_admins ca where ca.conversation_id=p_conversation_id and ca.user_id=p_user_id limit 1;
 if v_role in ('owner','admin','moderator','publisher') and v_actor<>v_creator then
  raise exception using errcode='42501',message='only_owner_can_remove_channel_staff';
 end if;
 delete from public.conversation_admins where conversation_id=p_conversation_id and user_id=p_user_id;
 delete from public.conversation_members where conversation_id=p_conversation_id and user_id=p_user_id;
 if not found then raise exception 'subscriber_not_found'; end if;
 insert into public.group_audit_logs(conversation_id,actor_id,action,target_user_id) values(p_conversation_id,v_actor,'channel_subscriber_removed',p_user_id);
 insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id) values(p_conversation_id,v_actor,'channel_subscriber_removed',p_user_id);
 return true;
end;
$$;