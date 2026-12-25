-- Keep conversation permission switches authoritative in the database.
-- Allow group members to create invite links when the group-wide setting is enabled.

alter table public.conversation_settings
  alter column who_can_create_invite_link
  set default 'all_members'::public.conversation_actor_scope;

update public.conversation_settings s
set who_can_create_invite_link = 'all_members'::public.conversation_actor_scope,
    updated_at = now()
from public.conversations c
where c.id = s.conversation_id and c.type = 'group';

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

  if v_type='channel' and p_permission in ('SEND_MESSAGE','SEND_MEDIA') then
    return v_role in ('owner','admin','publisher');
  end if;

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

  if v_type='channel' and p_permission in ('SEND_MESSAGE','SEND_MEDIA') then
    return v_role in ('owner','admin','publisher');
  end if;
  if v_type='channel' and p_permission in
    ('SEND_MESSAGE','SEND_MEDIA','ADD_MEMBER','CREATE_INVITE_LINK','REVOKE_INVITE_LINK',
     'PIN_MESSAGE','DELETE_ANY_MESSAGE','EDIT_GROUP_INFO')
     and v_role not in ('owner','admin') then
    return false;
  end if;
  if v_type='channel' and v_role='subscriber'
     and p_permission in ('MUTE_MEMBER','BAN_MEMBER') then return false; end if;

  -- Master switches must be enforced here, not only reflected in the UI matrix.
  v_switch := null;
  if v_type='group' then
    select gs.enabled into v_switch from public.group_settings gs
      where gs.chat_id=p_conversation_id and gs.permission_code=v_switch_key;
  else
    select cs.enabled into v_switch from public.channel_settings cs
      where cs.chat_id=p_conversation_id and cs.permission_code=v_switch_key;
  end if;
  if found and not coalesce(v_switch,false) then return false; end if;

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
$function$;

CREATE OR REPLACE FUNCTION public.get_conversation_permission_matrix(p_conversation_id uuid)
 RETURNS TABLE(role text, permission_key text, enabled boolean)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'private'
AS $function$
declare
  v_type text;
  v_settings public.conversation_settings%rowtype;
  v_actor_role text;
  v_role text;
  v_permission text;
  v_value boolean;
  v_switch boolean;
  v_keys text[];
begin
  v_actor_role:=public.conversation_actor_role(p_conversation_id,auth.uid());
  if v_actor_role is null or v_actor_role not in ('owner','admin') then
    raise exception using errcode='42501',message='permission_denied';
  end if;
  select type into v_type from public.conversations where id=p_conversation_id;
  if v_type not in ('group','channel') then raise exception 'conversation_not_found'; end if;
  select * into v_settings from public.conversation_settings where conversation_id=p_conversation_id;

  if v_type='group' then
    v_keys:=array['send_messages','send_media','send_stickers','add_members','create_invite_link','revoke_invite_link','pin_messages','delete_others_messages','edit_group_info','mention_all','mute_member','remove_member','change_role','approve_join','lock_group','delete_group','leave_group','react'];
  else
    v_keys:=array['send_messages','send_media','edit_own_message','delete_others_messages','add_admin','remove_admin','edit_channel_info','create_invite_link','revoke_invite_link','pin_messages','mute_channel','react','comment','toggle_comments','cross_post','delete_channel','leave_channel'];
  end if;

  for v_role in select unnest(case when v_type='group' then array['admin','member'] else array['admin','publisher','subscriber'] end)
  loop
    foreach v_permission in array v_keys loop
      select rp.enabled into v_value from public.conversation_role_permissions rp
        where rp.conversation_id=p_conversation_id and rp.role=v_role
          and rp.permission_key=v_permission;
      if not found then
        if v_permission in ('add_admin','remove_admin','cross_post','delete_channel','delete_group') then v_value:=false;
        elsif v_permission in ('change_role','lock_group') then v_value:=v_type='group' and v_role='admin';
        elsif v_permission='toggle_comments' then v_value:=v_type='channel' and v_role='admin';
        elsif v_permission in ('mute_channel','leave_group','leave_channel') then v_value:=true;
        elsif v_permission='delete_others_messages' then v_value:=v_role='admin';
        elsif v_permission='edit_own_message' then v_value:=v_type='channel' and v_role in ('admin','publisher');
        else
          v_value:=private.default_role_permission(
            v_type,v_role,
            case v_permission
              when 'send_stickers' then 'send_stickers_gifs'
              when 'mute_member' then 'mute_members'
              when 'remove_member' then 'remove_members'
              when 'delete_others_messages' then 'delete_messages'
              else v_permission
            end,
            v_settings
          );
        end if;
      end if;

      if v_type='channel' and v_role='subscriber' and v_permission in
        ('send_messages','send_media','edit_own_message','add_admin','remove_admin',
         'edit_channel_info','create_invite_link','revoke_invite_link','pin_messages',
         'toggle_comments','cross_post','delete_channel') then
        v_value:=false;
      end if;
      if v_type='channel' and v_role='publisher' and v_permission in
        ('add_admin','remove_admin','edit_channel_info','create_invite_link',
         'revoke_invite_link','pin_messages','toggle_comments','cross_post',
         'delete_channel','delete_others_messages') then
        v_value:=false;
      end if;
      if v_type='channel' and v_role='admin' and v_permission in
        ('add_admin','remove_admin','cross_post','delete_channel') then
        v_value:=false;
      end if;
      if v_type='group' and v_role='member' and v_permission in
        ('revoke_invite_link','pin_messages','delete_others_messages','edit_group_info',
         'mention_all','mute_member','remove_member','change_role','approve_join',
         'lock_group','delete_group') then
        v_value:=false;
      end if;
      if v_type='group' and v_role='member'
         and v_permission='create_invite_link'
         and v_settings.who_can_create_invite_link='admins_only' then
        v_value:=false;
      end if;
      v_switch:=null;
      if v_type='group' then
        select gs.enabled into v_switch from public.group_settings gs
          where gs.chat_id=p_conversation_id and gs.permission_code=v_permission;
      else
        select cs.enabled into v_switch from public.channel_settings cs
          where cs.chat_id=p_conversation_id and cs.permission_code=v_permission;
      end if;
      if found and not coalesce(v_switch,false) then v_value:=false; end if;
      return query select v_role,v_permission,coalesce(v_value,false);
    end loop;
  end loop;
end;
$function$;

CREATE OR REPLACE FUNCTION public.set_chat_permission_setting(p_chat_id uuid, p_permission_code text, p_enabled boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private'
AS $function$
declare
  v_type text;
  v_role text;
begin
  if auth.uid() is null then
    raise exception using errcode='42501',message='not_authenticated';
  end if;

  select c.type into v_type
  from public.conversations c
  where c.id=p_chat_id
  for update;

  if v_type not in ('group','channel') then
    raise exception using errcode='22023',message='chat_not_found';
  end if;

  v_role:=public.conversation_actor_role(p_chat_id,auth.uid());
  if v_role not in ('owner','admin') then
    raise exception using errcode='42501',message='permission_setting_not_permitted';
  end if;

  if v_type='group' then
    if p_permission_code not in (
      'send_messages','send_media','send_stickers','add_members',
      'create_invite_link','revoke_invite_link','pin_messages',
      'delete_others_messages','edit_group_info','mention_all',
      'mute_member','remove_member','change_role','approve_join',
      'lock_group','delete_group','leave_group'
    ) then
      raise exception using errcode='22023',message='invalid_group_permission_code';
    end if;

    insert into public.group_settings(chat_id,permission_code,enabled,set_by,updated_at)
    values(p_chat_id,p_permission_code,p_enabled,auth.uid(),now())
    on conflict(chat_id,permission_code) do update
      set enabled=excluded.enabled,set_by=auth.uid(),updated_at=now();

    update public.conversations c
    set group_allow_member_text=case when p_permission_code='send_messages' then p_enabled else c.group_allow_member_text end,
        group_allow_member_media=case when p_permission_code='send_media' then p_enabled else c.group_allow_member_media end,
        group_allow_member_stickers_gifs=case when p_permission_code='send_stickers' then p_enabled else c.group_allow_member_stickers_gifs end,
        only_admins_can_post=not (
          (case when p_permission_code='send_messages' then p_enabled else coalesce(c.group_allow_member_text,true) end)
          or (case when p_permission_code='send_media' then p_enabled else coalesce(c.group_allow_member_media,true) end)
          or (case when p_permission_code='send_stickers' then p_enabled else coalesce(c.group_allow_member_stickers_gifs,true) end)
        )
    where c.id=p_chat_id and c.type='group';

    if p_permission_code='send_messages' then
      update public.conversation_settings
      set who_can_send_messages=case when p_enabled
          then 'all_members'::public.conversation_actor_scope
          else 'admins_only'::public.conversation_actor_scope end,
          updated_by=auth.uid(),updated_at=now()
      where conversation_id=p_chat_id;
    elsif p_permission_code='add_members' then
      update public.conversation_settings
      set who_can_add_members=case when p_enabled
          then 'all_members'::public.conversation_actor_scope
          else 'admins_only'::public.conversation_actor_scope end,
          updated_by=auth.uid(),updated_at=now()
      where conversation_id=p_chat_id;
    elsif p_permission_code='create_invite_link' then
      update public.conversation_settings
      set who_can_create_invite_link=case when p_enabled
          then 'all_members'::public.conversation_actor_scope
          else 'admins_only'::public.conversation_actor_scope end,
          updated_by=auth.uid(),updated_at=now()
      where conversation_id=p_chat_id;
    elsif p_permission_code='pin_messages' then
      update public.conversation_settings
      set who_can_pin=case when p_enabled
          then 'all_members'::public.conversation_actor_scope
          else 'admins_only'::public.conversation_actor_scope end,
          updated_by=auth.uid(),updated_at=now()
      where conversation_id=p_chat_id;
    elsif p_permission_code='edit_group_info' then
      update public.conversation_settings
      set who_can_edit_info=case when p_enabled
          then 'all_members'::public.conversation_actor_scope
          else 'admins_only'::public.conversation_actor_scope end,
          updated_by=auth.uid(),updated_at=now()
      where conversation_id=p_chat_id;
    end if;
  else
    if p_permission_code not in (
      'send_messages','send_media','edit_own_message','delete_others_messages',
      'add_admin','remove_admin','edit_channel_info','create_invite_link',
      'revoke_invite_link','pin_messages','mute_channel','react','comment',
      'toggle_comments','cross_post','delete_channel','leave_channel'
    ) then
      raise exception using errcode='22023',message='invalid_channel_permission_code';
    end if;

    if p_permission_code in ('cross_post','add_admin','remove_admin','delete_channel')
      and v_role<>'owner' then
      raise exception using errcode='42501',message='only_owner_can_configure_channel_staff_and_cross_post';
    end if;

    insert into public.channel_settings(chat_id,permission_code,enabled,set_by,updated_at)
    values(p_chat_id,p_permission_code,p_enabled,auth.uid(),now())
    on conflict(chat_id,permission_code) do update
      set enabled=excluded.enabled,set_by=auth.uid(),updated_at=now();
  end if;
end;
$function$;
