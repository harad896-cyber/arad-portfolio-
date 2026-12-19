begin;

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

  if p_permission='send_stickers_gifs' then
    if v_type='group' then return v_role in ('owner','admin') or coalesce(v_group_stickers,true); end if;
    return v_role in ('owner','admin') or (v_type='channel' and v_channel_mode='two_way' and v_role='subscriber');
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
  if v_permission is not null then return private.has_conversation_permission(p_conversation_id,v_permission,p_user_id); end if;
  return false;
end $$;

drop policy if exists messages_insert_member on public.messages;
create policy messages_insert_member
on public.messages
for insert to authenticated
with check (
  sender_id=(select auth.uid())
  and exists (
    select 1 from public.conversation_members cm
    where cm.conversation_id=messages.conversation_id and cm.user_id=(select auth.uid())
  )
  and exists (
    select 1 from public.conversations c
    where c.id=messages.conversation_id
      and (
        (
          c.type='direct'
          and (
            private.conversation_has_prior_messages(c.id)
            or exists (
              select 1 from public.conversation_members peer
              join public.friend_requests fr
                on fr.status='accepted'
               and (
                 (fr.requester_id=(select auth.uid()) and fr.recipient_id=peer.user_id)
                 or (fr.requester_id=peer.user_id and fr.recipient_id=(select auth.uid()))
               )
              where peer.conversation_id=c.id and peer.user_id<>(select auth.uid())
            )
          )
        )
        or (
          c.type in ('group','channel')
          and public.has_conversation_permission(
            c.id,
            case
              when lower(coalesce(messages.message_type,'text')) in ('text','system') then 'send_messages'
              when lower(coalesce(messages.message_type,'text')) in ('sticker','stickers','gif','giphy','animation') then 'send_stickers_gifs'
              else 'send_media'
            end,
            (select auth.uid())
          )
        )
      )
  )
);

revoke all on function public.has_conversation_permission(uuid,text,uuid) from public,anon;
grant execute on function public.has_conversation_permission(uuid,text,uuid) to authenticated;

commit;
