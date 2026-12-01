create or replace function public.has_conversation_permission(
  p_conversation_id uuid,
  p_permission text,
  p_user_id uuid default auth.uid()
) returns boolean
language plpgsql
stable
security definer
set search_path = public, private
as $function$
declare
  v_permission public.conversation_permission_v2;
  v_role text;
  v_allowed boolean;
begin
  v_role := public.conversation_actor_role(p_conversation_id,p_user_id);
  if v_role is null then return false; end if;

  if p_permission in ('approve_join','mention_all') then
    select enabled into v_allowed
    from public.conversation_role_permissions
    where conversation_id=p_conversation_id and role=v_role and permission_key=p_permission;
    if found then return coalesce(v_allowed,false); end if;
    if p_permission='approve_join' then return v_role in ('owner','admin'); end if;
    return v_role in ('owner','admin','moderator');
  end if;

  if p_permission='manage_admins' then return v_role='owner'; end if;

  v_permission := case p_permission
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
    else null
  end;

  if v_permission is not null then
    return private.has_conversation_permission(p_conversation_id,v_permission,p_user_id);
  end if;
  return false;
end;
$function$;
