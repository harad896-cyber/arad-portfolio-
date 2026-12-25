-- Enforce group-wide master switches for join approval and mention-all.

CREATE OR REPLACE FUNCTION public.has_conversation_permission(p_conversation_id uuid, p_permission text, p_user_id uuid DEFAULT auth.uid())
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'private'
AS $function$
declare
  v_type text;
  v_role text;
  v_permission public.conversation_permission_v2;
  v_allowed boolean;
  v_key text;
begin
  if p_user_id is null then return false; end if;
  v_role:=public.conversation_actor_role(p_conversation_id,p_user_id);
  if v_role is null then return false; end if;
  select type into v_type from public.conversations where id=p_conversation_id;
  if v_type not in ('group','channel') then return false; end if;
  if p_permission='manage_admins' then return v_role='owner'; end if;

  -- These two group capabilities are stored outside the enum-backed
  -- permission matrix, so their master switches must be enforced here too.
  if p_permission in ('approve_join','mention_all') then
    if v_type<>'group' then return false; end if;
    if v_role='owner' then return true; end if;

    select gs.enabled into v_allowed
    from public.group_settings gs
    where gs.chat_id=p_conversation_id and gs.permission_code=p_permission;
    if found and not coalesce(v_allowed,false) then return false; end if;

    if p_permission='approve_join' then
      select ep.allowed into v_allowed
      from public.group_admin_extended_permissions ep
      where ep.conversation_id=p_conversation_id
        and ep.user_id=p_user_id and ep.permission_key='APPROVE_JOIN';
      if found then return coalesce(v_allowed,false); end if;
      select rp.enabled into v_allowed
      from public.conversation_role_permissions rp
      where rp.conversation_id=p_conversation_id
        and rp.role=v_role and rp.permission_key='approve_join';
      if found then return coalesce(v_allowed,false); end if;
      return v_role='admin';
    end if;

    select rp.enabled into v_allowed
    from public.conversation_role_permissions rp
    where rp.conversation_id=p_conversation_id
      and rp.role=v_role and rp.permission_key='mention_all';
    if found then return coalesce(v_allowed,false); end if;
    return v_role in ('admin','moderator');
  end if;

  v_key:=case p_permission
    when 'edit_group_rules' then 'EDIT_GROUP_RULES'
    when 'manage_events' then 'MANAGE_EVENTS'
    when 'anonymous_admin' then 'ANONYMOUS_ADMIN'
    else null end;
  if v_key is not null then
    select ep.allowed into v_allowed from public.group_admin_extended_permissions ep
      where ep.conversation_id=p_conversation_id and ep.user_id=p_user_id
        and ep.permission_key=v_key;
    if found then return v_allowed; end if;
    if p_permission='anonymous_admin' then return v_role='owner'; end if;
    return v_role in ('owner','admin');
  end if;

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
    when 'ban_members' then 'BAN_MEMBER'::public.conversation_permission_v2
    when 'remove_members' then 'BAN_MEMBER'::public.conversation_permission_v2
    when 'view_members' then 'VIEW_MEMBERS'::public.conversation_permission_v2
    when 'react' then 'REACT'::public.conversation_permission_v2
    when 'comment' then 'COMMENT'::public.conversation_permission_v2
    else null end;
  if v_permission is null then return false; end if;
  if v_role in ('owner','admin','moderator') then
    select o.allowed into v_allowed from public.conversation_permission_overrides o
      where o.conversation_id=p_conversation_id and o.user_id=p_user_id
        and o.permission=v_permission;
    if found then return coalesce(v_allowed,false); end if;
  end if;
  return private.has_conversation_permission(p_conversation_id,v_permission,p_user_id);
end;
$function$
