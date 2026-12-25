begin;

create or replace function public.has_conversation_permission(
  p_conversation_id uuid,
  p_permission text,
  p_user_id uuid default auth.uid()
) returns boolean
language plpgsql
stable
security definer
set search_path='public','private'
as $function$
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
  if p_user_id is null then return false; end if;
  v_role:=public.conversation_actor_role(p_conversation_id,p_user_id);
  if v_role is null then return false; end if;
  select type,channel_mode,group_allow_member_text,group_allow_member_media,
         group_allow_member_stickers_gifs
    into v_type,v_channel_mode,v_group_text,v_group_media,v_group_stickers
    from public.conversations where id=p_conversation_id;
  if v_type not in ('group','channel') then return false; end if;

  if v_type='group' and p_permission in ('create_invite_link','revoke_invite_link') then
    return v_role='owner';
  end if;

  if v_type='channel'
     and p_permission in ('send_messages','send_media','send_stickers_gifs') then
    return v_role in ('owner','admin','publisher');
  end if;
  if p_permission='send_stickers_gifs' then
    if v_type='group' then return v_role in ('owner','admin') or coalesce(v_group_stickers,true); end if;
    return false;
  end if;
  if v_type='group' and v_role not in ('owner','admin') then
    if p_permission='send_messages' and not coalesce(v_group_text,true) then return false; end if;
    if p_permission='send_media' and not coalesce(v_group_media,true) then return false; end if;
  end if;
  if p_permission in ('approve_join','mention_all') then
    select enabled into v_allowed from public.conversation_role_permissions
      where conversation_id=p_conversation_id and role=v_role and permission_key=p_permission;
    if found then return coalesce(v_allowed,false); end if;
    if p_permission='approve_join' then return v_role in ('owner','admin'); end if;
    return v_type='group' and v_role in ('owner','admin','moderator');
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
    when 'ban_members' then 'BAN_MEMBER'::public.conversation_permission_v2
    when 'remove_members' then 'BAN_MEMBER'::public.conversation_permission_v2
    when 'view_members' then 'VIEW_MEMBERS'::public.conversation_permission_v2
    when 'react' then 'REACT'::public.conversation_permission_v2
    when 'comment' then 'COMMENT'::public.conversation_permission_v2
    else null end;
  if v_permission is not null then
    return private.has_conversation_permission(p_conversation_id,v_permission,p_user_id);
  end if;
  return false;
end;
$function$;

create or replace function public.update_group_settings(
  p_conversation_id uuid,p_title text,p_description text,p_avatar_url text,p_is_public boolean,
  p_username text,p_join_approval boolean,p_only_admins_can_post boolean,p_only_admins_can_add boolean,
  p_auto_delete_seconds integer,p_allow_reactions boolean
) returns void
language plpgsql security definer set search_path='public','private'
as $$
declare
 uid uuid:=auth.uid();
 v_role text;
 current_row public.conversations%rowtype;
 clean_username text:=nullif(lower(trim(coalesce(p_username,''))),'');
 v_auto_delete_seconds integer;
begin
 if uid is null then raise exception using errcode='42501',message='not_authenticated'; end if;
 select * into current_row from public.conversations where id=p_conversation_id and type='group' for update;
 if not found then raise exception 'not_group'; end if;
 v_role:=public.conversation_actor_role(p_conversation_id,uid);
 if not private.has_conversation_permission(p_conversation_id,'EDIT_GROUP_INFO'::public.conversation_permission_v2,uid) then
  raise exception using errcode='42501',message='edit_group_not_permitted';
 end if;

 if v_role='admin' and (
   coalesce(p_is_public,current_row.is_public) is distinct from current_row.is_public
   or (p_username is not null and clean_username is distinct from lower(coalesce(current_row.username,'')))
   or coalesce(p_description,current_row.description) is distinct from current_row.description
   or coalesce(p_join_approval,current_row.join_approval) is distinct from current_row.join_approval
   or coalesce(p_only_admins_can_post,current_row.only_admins_can_post) is distinct from current_row.only_admins_can_post
   or coalesce(p_only_admins_can_add,current_row.only_admins_can_add) is distinct from current_row.only_admins_can_add
   or coalesce(p_auto_delete_seconds,current_row.auto_delete_seconds) is distinct from current_row.auto_delete_seconds
   or coalesce(p_allow_reactions,current_row.allow_reactions) is distinct from current_row.allow_reactions
 ) then
   raise exception using errcode='42501',message='owner_only_group_structure_settings';
 end if;
 if v_role not in ('owner','admin') and (
   coalesce(p_is_public,current_row.is_public) is distinct from current_row.is_public
   or (p_username is not null and clean_username is distinct from lower(coalesce(current_row.username,'')))
   or coalesce(p_description,current_row.description) is distinct from current_row.description
   or coalesce(p_join_approval,current_row.join_approval) is distinct from current_row.join_approval
   or coalesce(p_only_admins_can_post,current_row.only_admins_can_post) is distinct from current_row.only_admins_can_post
   or coalesce(p_only_admins_can_add,current_row.only_admins_can_add) is distinct from current_row.only_admins_can_add
   or coalesce(p_auto_delete_seconds,current_row.auto_delete_seconds) is distinct from current_row.auto_delete_seconds
   or coalesce(p_allow_reactions,current_row.allow_reactions) is distinct from current_row.allow_reactions
 ) then
   raise exception using errcode='42501',message='security_settings_admin_only';
 end if;

 if p_auto_delete_seconds is not null and p_auto_delete_seconds not in (0,86400,604800,2592000) then raise exception 'invalid_auto_delete_seconds'; end if;
 if coalesce(p_is_public,current_row.is_public) and clean_username is null and coalesce(current_row.username,'')='' then raise exception 'public_conversation_requires_username'; end if;
 if clean_username is not null and clean_username !~ '^[a-z0-9_]{3,32}$' then raise exception 'invalid_conversation_username'; end if;
 if clean_username is not null and exists(select 1 from public.conversations where lower(username)=clean_username and id<>p_conversation_id) then raise exception 'username_taken'; end if;

 update public.conversations set
  title=coalesce(nullif(trim(p_title),''),title),
  description=case when v_role='owner' then coalesce(p_description,description) else description end,
  avatar_url=coalesce(p_avatar_url,avatar_url),
  is_public=case when v_role='owner' then coalesce(p_is_public,is_public) else is_public end,
  username=case when v_role='owner' and p_username is not null then clean_username else username end,
  join_approval=case when v_role='owner' then coalesce(p_join_approval,join_approval) else join_approval end,
  only_admins_can_post=case when v_role='owner' then coalesce(p_only_admins_can_post,only_admins_can_post) else only_admins_can_post end,
  only_admins_can_add=case when v_role='owner' then coalesce(p_only_admins_can_add,only_admins_can_add) else only_admins_can_add end,
  auto_delete_seconds=case when v_role='owner' then coalesce(p_auto_delete_seconds,auto_delete_seconds) else auto_delete_seconds end,
  allow_reactions=case when v_role='owner' then coalesce(p_allow_reactions,allow_reactions) else allow_reactions end
 where id=p_conversation_id;

 if v_role='owner' and p_auto_delete_seconds is not null then
  select auto_delete_seconds into v_auto_delete_seconds from public.conversations where id=p_conversation_id;
  if coalesce(v_auto_delete_seconds,0)=0 then
    delete from public.message_ttl where conversation_id=p_conversation_id;
  else
    insert into public.message_ttl(conversation_id,ttl_seconds,enabled_by,updated_at)
    values(p_conversation_id,v_auto_delete_seconds,uid,now())
    on conflict(conversation_id) do update set ttl_seconds=excluded.ttl_seconds,enabled_by=excluded.enabled_by,updated_at=now();
  end if;
 end if;
 insert into public.group_audit_logs(conversation_id,actor_id,action,details)
 values(p_conversation_id,uid,'settings_updated',jsonb_build_object('type','group','title',p_title,'is_public',p_is_public,'username',clean_username,'p_auto_delete_seconds',p_auto_delete_seconds,'allow_reactions',p_allow_reactions));
 insert into public.conversation_security_audit(conversation_id,actor_id,action,details)
 values(p_conversation_id,uid,'group_settings_updated',jsonb_build_object('title',p_title,'is_public',p_is_public,'username',clean_username));
end;
$$;

revoke all on function public.has_conversation_permission(uuid,text,uuid) from public, anon;
grant execute on function public.has_conversation_permission(uuid,text,uuid) to authenticated;
revoke all on function public.update_group_settings(uuid,text,text,text,boolean,text,boolean,boolean,boolean,integer,boolean) from public, anon;
grant execute on function public.update_group_settings(uuid,text,text,text,boolean,text,boolean,boolean,boolean,integer,boolean) to authenticated;

commit;
