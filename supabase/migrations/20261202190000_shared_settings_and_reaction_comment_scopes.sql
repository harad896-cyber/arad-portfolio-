begin;

create or replace function private.default_role_permission(
  p_type text,p_role text,p_permission text,p_settings public.conversation_settings
) returns boolean
language plpgsql
immutable
set search_path=''
as $$
begin
  if p_role='owner' then return true; end if;
  if p_type='channel' then
    if p_permission in ('send_messages','send_media','add_members','remove_members','create_invite_link','revoke_invite_link',
      'pin_messages','delete_messages','edit_group_info','mute_members','ban_members','approve_join') then
      return p_role='admin';
    end if;
    if p_permission='view_members' then return p_role in ('admin','moderator','subscriber'); end if;
    if p_permission='react' then
      if not coalesce(p_settings.allow_reactions,false) then return false; end if;
      if p_settings.who_can_react='owner_only' then return false; end if;
      if p_settings.who_can_react='admins_only' then return p_role='admin'; end if;
      return p_role in ('admin','moderator','subscriber');
    end if;
    if p_permission='comment' then
      if not coalesce(p_settings.comments_enabled,false) then return false; end if;
      if p_settings.who_can_comment='owner_only' then return false; end if;
      if p_settings.who_can_comment='admins_only' then return p_role='admin'; end if;
      return p_role in ('admin','moderator','subscriber');
    end if;
    return false;
  end if;
  if p_type='group' then
    if p_permission in ('send_messages','send_media') then return p_settings.who_can_send_messages='all_members' or p_role in ('admin','owner'); end if;
    if p_permission='add_members' then return p_settings.who_can_add_members='all_members' or p_role in ('admin','owner'); end if;
    if p_permission='create_invite_link' then return p_settings.who_can_create_invite_link='all_members' or p_role in ('admin','owner'); end if;
    if p_permission='pin_messages' then return p_settings.who_can_pin='all_members' or p_role in ('admin','owner'); end if;
    if p_permission='edit_group_info' then return p_settings.who_can_edit_info='all_members' or p_role in ('admin','owner'); end if;
    if p_permission='view_members' then return true; end if;
    if p_permission='react' then
      if not coalesce(p_settings.allow_reactions,false) then return false; end if;
      if p_settings.who_can_react='owner_only' then return false; end if;
      if p_settings.who_can_react='admins_only' then return p_role='admin'; end if;
      return true;
    end if;
    if p_permission='delete_messages' then return p_role in ('admin','owner'); end if;
    if p_permission in ('remove_members','ban_members','mute_members','revoke_invite_link','approve_join') then return p_role in ('admin','owner'); end if;
    if p_permission='mention_all' then return p_role in ('admin','owner','moderator'); end if;
  end if;
  return false;
end;
$$;

create or replace function private.has_conversation_permission(
  p_conversation_id uuid,
  p_permission public.conversation_permission_v2,
  p_user_id uuid default auth.uid()
) returns boolean
language plpgsql
stable
security definer
set search_path='public','private'
as $$
declare
  v_type text;
  v_role text;
  v_settings public.conversation_settings%rowtype;
  v_key text;
  v_allowed boolean;
begin
  if p_user_id is null then return false; end if;
  select c.type into v_type from public.conversations c where c.id=p_conversation_id;
  v_role:=public.conversation_actor_role(p_conversation_id,p_user_id);
  if v_type not in ('group','channel') or v_role is null then return false; end if;
  if p_permission='MANAGE_ADMINS' then return v_role='owner'; end if;
  select * into v_settings from public.conversation_settings where conversation_id=p_conversation_id;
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

  if v_type='channel' and p_permission in
    ('SEND_MESSAGE','SEND_MEDIA','ADD_MEMBER','CREATE_INVITE_LINK','REVOKE_INVITE_LINK',
     'PIN_MESSAGE','DELETE_ANY_MESSAGE','EDIT_GROUP_INFO','MUTE_MEMBER','BAN_MEMBER') then
    return v_role in ('owner','admin');
  end if;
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

  select o.allowed into v_allowed
  from public.conversation_permission_overrides o
  where o.conversation_id=p_conversation_id and o.user_id=p_user_id and o.permission=p_permission;
  if found then return v_allowed; end if;

  select rp.enabled into v_allowed
  from public.conversation_role_permissions rp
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
end;
$$;

create or replace function public.update_conversation_shared_settings(
  p_conversation_id uuid,
  p_allow_reactions boolean,
  p_who_can_react public.conversation_actor_scope,
  p_comments_enabled boolean,
  p_who_can_comment public.conversation_actor_scope
) returns void
language plpgsql
security definer
set search_path='public','private'
as $$
declare v_type text; v_role text;
begin
  if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  v_role:=public.conversation_actor_role(p_conversation_id,auth.uid());
  if v_role not in ('owner','admin') then raise exception using errcode='42501',message='settings_admin_only'; end if;
  select type into v_type from public.conversations where id=p_conversation_id;
  if v_type not in ('group','channel') then raise exception 'conversation_not_found'; end if;
  if v_type='group' and p_comments_enabled then raise exception using errcode='22023',message='comments_are_channel_only'; end if;

  update public.conversation_settings
  set allow_reactions=coalesce(p_allow_reactions,false),
      who_can_react=p_who_can_react,
      comments_enabled=(v_type='channel' and coalesce(p_comments_enabled,false)),
      who_can_comment=case when v_type='channel' then p_who_can_comment else 'all_members'::public.conversation_actor_scope end,
      updated_by=auth.uid(),
      updated_at=now()
  where conversation_id=p_conversation_id;
  if not found then raise exception 'conversation_settings_missing'; end if;

  update public.conversations set allow_reactions=coalesce(p_allow_reactions,false)
  where id=p_conversation_id;

  insert into public.group_audit_logs(conversation_id,actor_id,action,details)
  values(p_conversation_id,auth.uid(),'shared_settings_updated',jsonb_build_object(
    'type',v_type,'allow_reactions',p_allow_reactions,'who_can_react',p_who_can_react,
    'comments_enabled',case when v_type='channel' then p_comments_enabled else false end,
    'who_can_comment',case when v_type='channel' then p_who_can_comment else 'all_members' end
  ));
  insert into public.conversation_security_audit(conversation_id,actor_id,action,details)
  values(p_conversation_id,auth.uid(),'shared_settings_updated',jsonb_build_object(
    'type',v_type,'allow_reactions',p_allow_reactions,'who_can_react',p_who_can_react,
    'comments_enabled',case when v_type='channel' then p_comments_enabled else false end,
    'who_can_comment',case when v_type='channel' then p_who_can_comment else 'all_members' end
  ));
end;
$$;

revoke all on function public.update_conversation_shared_settings(uuid,boolean,public.conversation_actor_scope,boolean,public.conversation_actor_scope) from public,anon;
grant execute on function public.update_conversation_shared_settings(uuid,boolean,public.conversation_actor_scope,boolean,public.conversation_actor_scope) to authenticated;

commit;