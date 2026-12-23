-- Ensure channel-wide permission switches are enforced for publishers and admins.
-- The owner remains above conversation-level switches.

CREATE OR REPLACE FUNCTION private.has_conversation_permission(p_conversation_id uuid, p_permission conversation_permission_v2, p_user_id uuid DEFAULT auth.uid())
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'private'
AS $function$
declare
  v_type text;
  v_role text;
  v_settings public.conversation_settings%rowtype;
  v_key text;
  v_switch_key text;
  v_allowed boolean;
  v_switch boolean;
begin
  if p_user_id is null then return false; end if;
  select c.type into v_type from public.conversations c where c.id=p_conversation_id;
  v_role:=public.conversation_actor_role(p_conversation_id,p_user_id);
  if v_type not in ('group','channel') or v_role is null then return false; end if;
  if p_permission='MANAGE_ADMINS' then return v_role='owner'; end if;

  select * into v_settings from public.conversation_settings
    where conversation_id=p_conversation_id;
  if not found then return false; end if;

  v_key:=case p_permission
    when 'SEND_MESSAGE' then 'send_messages'
    when 'SEND_MEDIA' then 'send_media'
    when 'ADD_MEMBER' then 'add_members'
    when 'CREATE_INVITE_LINK' then 'create_invite_link'
    when 'REVOKE_INVITE_LINK' then 'revoke_invite_link'
    when 'PIN_MESSAGE' then 'pin_messages'
    when 'DELETE_ANY_MESSAGE' then 'delete_messages'
    when 'EDIT_GROUP_INFO' then 'edit_group_info'
    when 'MUTE_MEMBER' then 'mute_members'
    when 'BAN_MEMBER' then 'ban_members'
    when 'VIEW_MEMBERS' then 'view_members'
    when 'REACT' then 'react'
    when 'COMMENT' then 'comment'
    else null end;
  if v_key is null then return false; end if;

  v_switch_key:=case p_permission
    when 'SEND_MESSAGE' then 'send_messages'
    when 'SEND_MEDIA' then 'send_media'
    when 'ADD_MEMBER' then 'add_members'
    when 'CREATE_INVITE_LINK' then 'create_invite_link'
    when 'REVOKE_INVITE_LINK' then 'revoke_invite_link'
    when 'PIN_MESSAGE' then 'pin_messages'
    when 'DELETE_ANY_MESSAGE' then 'delete_others_messages'
    when 'EDIT_GROUP_INFO' then case when v_type='channel' then 'edit_channel_info' else 'edit_group_info' end
    when 'MUTE_MEMBER' then 'mute_member'
    when 'BAN_MEMBER' then 'remove_member'
    when 'REACT' then 'react'
    when 'COMMENT' then 'comment'
    else v_key end;

  -- Enforce the persisted master switch for both groups and channels.
  -- The owner remains above conversation-level switches.
  v_switch := null;
  if v_type='group' then
    select gs.enabled into v_switch from public.group_settings gs
      where gs.chat_id=p_conversation_id and gs.permission_code=v_switch_key;
  else
    select cs.enabled into v_switch from public.channel_settings cs
      where cs.chat_id=p_conversation_id and cs.permission_code=v_switch_key;
  end if;
  if found and not coalesce(v_switch,false) and v_role<>'owner' then return false; end if;

  if v_type='channel' and p_permission in ('SEND_MESSAGE','SEND_MEDIA')
     and v_role not in ('owner','admin','publisher') then
    return false;
  end if;
  if v_type='channel' and p_permission in
    ('ADD_MEMBER','CREATE_INVITE_LINK','REVOKE_INVITE_LINK',
     'PIN_MESSAGE','DELETE_ANY_MESSAGE','EDIT_GROUP_INFO')
     and v_role not in ('owner','admin') then
    return false;
  end if;
  if v_type='channel' and v_role='subscriber'
     and p_permission in ('MUTE_MEMBER','BAN_MEMBER') then return false; end if;

  if p_permission='DELETE_ANY_MESSAGE' and v_role not in ('owner','admin')
     and not exists(
       select 1 from public.conversation_permission_overrides o
       where o.conversation_id=p_conversation_id and o.user_id=p_user_id
         and o.permission=p_permission
     ) then
    return false;
  end if;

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

  select o.allowed into v_allowed from public.conversation_permission_overrides o
    where o.conversation_id=p_conversation_id and o.user_id=p_user_id
      and o.permission=p_permission;
  if found then return v_allowed; end if;

  select rp.enabled into v_allowed from public.conversation_role_permissions rp
    where rp.conversation_id=p_conversation_id and rp.role=v_role
      and rp.permission_key=v_key;
  if found then
    if v_type='group' and p_permission='ADD_MEMBER'
       and v_settings.who_can_add_members='admins_only' and v_role not in ('owner','admin') then return false; end if;
    if v_type='group' and p_permission='CREATE_INVITE_LINK'
       and v_settings.who_can_create_invite_link='admins_only' and v_role not in ('owner','admin') then return false; end if;
    if v_type='group' and p_permission in ('SEND_MESSAGE','SEND_MEDIA')
       and v_settings.who_can_send_messages='admins_only' and v_role not in ('owner','admin') then return false; end if;
    if v_type='group' and p_permission='PIN_MESSAGE'
       and v_settings.who_can_pin='admins_only' and v_role not in ('owner','admin') then return false; end if;
    if v_type='group' and p_permission='EDIT_GROUP_INFO'
       and v_settings.who_can_edit_info='admins_only' and v_role not in ('owner','admin') then return false; end if;
    return coalesce(v_allowed,false);
  end if;
  return private.default_role_permission(v_type,v_role,v_key,v_settings);
end;
$function$
