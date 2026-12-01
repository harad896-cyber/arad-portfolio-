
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
