begin;

-- Channel two-way mode grants followers the send capabilities through the same
-- permission resolver used by RLS and the client access snapshot.
create or replace function public.has_conversation_permission(
  p_conversation_id uuid,p_permission text,p_user_id uuid default auth.uid()
) returns boolean
language plpgsql stable security definer set search_path='public','private'
as $$
declare
  v_type text;
  v_role text;
  v_channel_mode text;
  v_group_text boolean;
  v_group_media boolean;
  v_group_stickers boolean;
  v_permission public.conversation_permission_v2;
  v_allowed boolean;
begin
  v_role:=public.conversation_actor_role(p_conversation_id,p_user_id);
  if v_role is null then return false; end if;
  select type,channel_mode,group_allow_member_text,group_allow_member_media,
         group_allow_member_stickers_gifs
    into v_type,v_channel_mode,v_group_text,v_group_media,v_group_stickers
    from public.conversations where id=p_conversation_id;
  if v_type='channel' and v_channel_mode='two_way'
     and v_role='subscriber' and p_permission in ('send_messages','send_media') then
    return true;
  end if;
  if v_type='group' and v_role not in ('owner','admin') then
    if p_permission='send_messages' and not coalesce(v_group_text,true) then return false; end if;
    if p_permission='send_media' and not coalesce(v_group_media,true) then return false; end if;
  end if;
  if p_permission='approve_join' or p_permission='mention_all' then
    select enabled into v_allowed from public.conversation_role_permissions
      where conversation_id=p_conversation_id and role=v_role and permission_key=p_permission;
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
  if v_permission is not null then
    return private.has_conversation_permission(p_conversation_id,v_permission,p_user_id);
  end if;
  return false;
end $$;

create or replace function public.get_conversation_access(p_conversation_id uuid)
returns jsonb language plpgsql stable security definer set search_path='public','private'
as $$
declare v_type text; v_role text; v_uid uuid:=auth.uid(); v_comments_enabled boolean;
begin
  if v_uid is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  select type into v_type from public.conversations where id=p_conversation_id;
  v_role:=public.conversation_actor_role(p_conversation_id,v_uid);
  if v_role is null then raise exception using errcode='42501',message='not_a_member'; end if;
  select comments_enabled into v_comments_enabled from public.conversation_settings where conversation_id=p_conversation_id;
  return jsonb_build_object(
    'type',v_type,'role',v_role,'comments_enabled',coalesce(v_comments_enabled,false),
    'permissions',jsonb_build_object(
      'send_messages',public.has_conversation_permission(p_conversation_id,'send_messages',v_uid),
      'send_media',public.has_conversation_permission(p_conversation_id,'send_media',v_uid),
      'send_stickers_gifs',v_type='group' and (v_role in ('owner','admin') or coalesce((select group_allow_member_stickers_gifs from public.conversations where id=p_conversation_id),true)),
      'add_members',public.has_conversation_permission(p_conversation_id,'add_members',v_uid),
      'create_invite_link',public.has_conversation_permission(p_conversation_id,'create_invite_link',v_uid),
      'revoke_invite_link',public.has_conversation_permission(p_conversation_id,'revoke_invite_link',v_uid),
      'pin_messages',public.has_conversation_permission(p_conversation_id,'pin_messages',v_uid),
      'delete_messages',public.has_conversation_permission(p_conversation_id,'delete_messages',v_uid),
      'edit_group_info',public.has_conversation_permission(p_conversation_id,'edit_group_info',v_uid),
      'manage_admins',public.has_conversation_permission(p_conversation_id,'manage_admins',v_uid),
      'mute_members',public.has_conversation_permission(p_conversation_id,'mute_members',v_uid),
      'ban_members',public.has_conversation_permission(p_conversation_id,'ban_members',v_uid),
      'remove_members',public.has_conversation_permission(p_conversation_id,'remove_members',v_uid),
      'view_members',public.has_conversation_permission(p_conversation_id,'view_members',v_uid),
      'react',public.has_conversation_permission(p_conversation_id,'react',v_uid),
      'comment',public.has_conversation_permission(p_conversation_id,'comment',v_uid),
      'approve_join',public.has_conversation_permission(p_conversation_id,'approve_join',v_uid),
      'mention_all',public.has_conversation_permission(p_conversation_id,'mention_all',v_uid)
    )
  );
end $$;

revoke all on function public.has_conversation_permission(uuid,text,uuid) from public,anon,authenticated;
grant execute on function public.has_conversation_permission(uuid,text,uuid) to authenticated;
revoke all on function public.get_conversation_access(uuid) from public,anon;
grant execute on function public.get_conversation_access(uuid) to authenticated;

commit;
