begin;

create or replace function private.has_conversation_permission(
  p_conversation_id uuid,
  p_permission public.conversation_permission_v2,
  p_user_id uuid default auth.uid()
) returns boolean
language plpgsql stable security definer set search_path='public','private'
as $$
declare
  v_type text;
  v_channel_mode text;
  v_role text;
  v_settings public.conversation_settings%rowtype;
  v_key text;
  v_allowed boolean;
begin
  if p_user_id is null then return false; end if;
  select c.type,c.channel_mode into v_type,v_channel_mode
    from public.conversations c where c.id=p_conversation_id;
  v_role:=public.conversation_actor_role(p_conversation_id,p_user_id);
  if v_type not in ('group','channel') or v_role is null then return false; end if;
  if p_permission='MANAGE_ADMINS' then return v_role='owner'; end if;
  if v_type='group' and p_permission in ('CREATE_INVITE_LINK','REVOKE_INVITE_LINK')
     and v_role not in ('owner','admin') then return false; end if;
  if v_type='channel' and v_channel_mode='two_way' and v_role='subscriber'
     and p_permission in ('SEND_MESSAGE','SEND_MEDIA') then return true; end if;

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
  if v_type='channel' and p_permission in
    ('SEND_MESSAGE','SEND_MEDIA','ADD_MEMBER','CREATE_INVITE_LINK','REVOKE_INVITE_LINK',
     'PIN_MESSAGE','DELETE_ANY_MESSAGE','EDIT_GROUP_INFO') then
    return v_role in ('owner','admin');
  end if;
  if v_type='channel' and v_role='subscriber' and p_permission in ('MUTE_MEMBER','BAN_MEMBER') then return false; end if;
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
end $$;

commit;
