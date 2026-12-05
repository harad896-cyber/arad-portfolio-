begin;

-- In Gapresan channels, publishing is restricted to owner/admin/publisher roles.
-- Channels remain broadcast-only; subscribers cannot publish.

create or replace function private.has_conversation_permission(
  p_conversation_id uuid,
  p_permission public.conversation_permission_v2,
  p_user_id uuid default auth.uid()
) returns boolean
language plpgsql stable security definer set search_path='public','private'
as $$
declare
  v_type text; v_channel_mode text; v_role text;
  v_settings public.conversation_settings%rowtype;
  v_key text; v_allowed boolean;
begin
  if p_user_id is null then return false; end if;
  select c.type,c.channel_mode into v_type,v_channel_mode
    from public.conversations c where c.id=p_conversation_id;
  v_role:=public.conversation_actor_role(p_conversation_id,p_user_id);
  if v_type not in ('group','channel') or v_role is null then return false; end if;
  if p_permission='MANAGE_ADMINS' then return v_role in ('owner','admin','publisher'); end if;
  if v_type='channel' and coalesce(v_channel_mode,'one_way')='one_way'
     and p_permission in ('SEND_MESSAGE','SEND_MEDIA') then
    return v_role in ('owner','admin','publisher');
  end if;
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
     'PIN_MESSAGE','DELETE_ANY_MESSAGE','EDIT_GROUP_INFO') and v_role not in ('owner','admin') then
    return false;
  end if;
  if v_type='channel' and v_role='subscriber' and p_permission in ('MUTE_MEMBER','BAN_MEMBER') then return false; end if;
  if p_permission='DELETE_ANY_MESSAGE' and v_role not in ('owner','admin') then return false; end if;
  if p_permission='REACT' then
    if not coalesce(v_settings.allow_reactions,false) then return false; end if;
    if v_settings.who_can_react='owner_only' and v_role not in ('owner','admin','publisher') then return false; end if;
    if v_settings.who_can_react='admins_only' and v_role not in ('owner','admin') then return false; end if;
  end if;
  if p_permission='COMMENT' then
    if v_type<>'channel' or not coalesce(v_settings.comments_enabled,false) then return false; end if;
    if v_settings.who_can_comment='owner_only' and v_role not in ('owner','admin','publisher') then return false; end if;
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

create or replace function public.has_conversation_permission(
  p_conversation_id uuid,p_permission text,p_user_id uuid default auth.uid()
) returns boolean
language plpgsql stable security definer set search_path='public','private'
as $$
declare
  v_type text; v_role text; v_channel_mode text;
  v_group_text boolean; v_group_media boolean; v_group_stickers boolean;
  v_permission public.conversation_permission_v2; v_allowed boolean;
begin
  if p_user_id is null then return false; end if;
  v_role:=public.conversation_actor_role(p_conversation_id,p_user_id);
  if v_role is null then return false; end if;
  select type,channel_mode,group_allow_member_text,group_allow_member_media,
         group_allow_member_stickers_gifs
    into v_type,v_channel_mode,v_group_text,v_group_media,v_group_stickers
    from public.conversations where id=p_conversation_id;
  if v_type not in ('group','channel') then return false; end if;
  if v_type='group' and p_permission in ('create_invite_link','revoke_invite_link')
     and v_role not in ('owner','admin') then return false; end if;

  if v_type='channel' and coalesce(v_channel_mode,'one_way')='one_way'
     and p_permission in ('send_messages','send_media','send_stickers_gifs') then
    return v_role in ('owner','admin','publisher');
  end if;
  if p_permission='send_stickers_gifs' then
    if v_type='group' then return v_role in ('owner','admin') or coalesce(v_group_stickers,true); end if;
    return v_type='channel' and v_channel_mode='two_way' and v_role='subscriber';
  end if;
  if v_type='channel' and v_channel_mode='two_way' and v_role='subscriber'
     and p_permission in ('send_messages','send_media') then return true; end if;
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
  if p_permission='manage_admins' then return v_role in ('owner','admin','publisher'); end if;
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
  if v_permission is not null then return private.has_conversation_permission(p_conversation_id,v_permission,p_user_id); end if;
  return false;
end $$;

create or replace function private.enforce_conversation_posting_rules()
returns trigger language plpgsql security definer set search_path=''
as $$
declare
  v_type text;
  v_role text;
  v_group_text boolean;
  v_group_media boolean;
  v_group_stickers boolean;
  v_channel_mode text;
  v_kind text:=lower(coalesce(new.message_type,'text'));
  v_actor uuid:=auth.uid();
begin
  if current_setting('request.jwt.claim.role',true)='service_role' then return new; end if;
  if v_actor is null or new.sender_id is distinct from v_actor then
    raise exception using errcode='42501',message='message_sender_mismatch';
  end if;
  select c.type,c.group_allow_member_text,c.group_allow_member_media,
         c.group_allow_member_stickers_gifs,c.channel_mode
    into v_type,v_group_text,v_group_media,v_group_stickers,v_channel_mode
    from public.conversations c where c.id=new.conversation_id;
  if not found then raise exception using errcode='42501',message='conversation_not_found'; end if;
  if v_type in ('group','channel') then
    v_role:=public.conversation_actor_role(new.conversation_id,v_actor);
    if v_role is null then raise exception using errcode='42501',message='not_a_conversation_member'; end if;
    if v_type='channel' then
      if coalesce(v_channel_mode,'one_way')='one_way' and v_role not in ('owner','admin','publisher') then
        raise exception using errcode='42501',message='channel_creator_only';
      end if;
    elsif v_role not in ('owner','admin') then
      if v_kind in ('sticker','stickers','gif','giphy','animation')
         and not coalesce(v_group_stickers,true) then
        raise exception using errcode='42501',message='group_stickers_gifs_locked';
      elsif v_kind in ('image','photo','video','short_video','audio','voice','file','document','attachment')
         and not coalesce(v_group_media,true) then
        raise exception using errcode='42501',message='group_media_locked';
      elsif v_kind not in ('sticker','stickers','gif','giphy','animation',
                           'image','photo','video','short_video','audio','voice','file','document','attachment')
         and not coalesce(v_group_text,true) then
        raise exception using errcode='42501',message='group_messages_locked';
      end if;
    end if;
  end if;
  return new;
end $$;

revoke all on function private.has_conversation_permission(uuid,public.conversation_permission_v2,uuid) from public,anon,authenticated;
revoke all on function public.has_conversation_permission(uuid,text,uuid) from public,anon;
grant execute on function public.has_conversation_permission(uuid,text,uuid) to authenticated;
revoke all on function private.enforce_conversation_posting_rules() from public,anon,authenticated;

update public.conversations set channel_mode='one_way', only_admins_can_post=true where type='channel' and (channel_mode is distinct from 'one_way' or only_admins_can_post is distinct from true);

commit;
