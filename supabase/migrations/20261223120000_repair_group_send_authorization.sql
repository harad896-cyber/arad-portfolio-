begin;

-- Keep the role resolver compatible with legacy group staff rows. The
-- authenticated caller can only resolve their own role; this does not expose
-- another user's membership.
create or replace function public.conversation_actor_role(
  p_conversation_id uuid,
  p_user_id uuid default auth.uid()
) returns text
language plpgsql stable security definer
set search_path=''
as $function$
declare v_type text; v_owner uuid; v_role text;
begin
  if auth.uid() is null or p_user_id is distinct from auth.uid() then return null; end if;
  select type,created_by into v_type,v_owner
  from public.conversations where id=p_conversation_id;
  if not found or v_type not in ('group','channel') then return null; end if;
  if v_owner=auth.uid() then return 'owner'; end if;
  if exists(select 1 from public.group_banned_members
    where conversation_id=p_conversation_id and user_id=auth.uid()) then return null; end if;

  select role into v_role from public.conversation_admins
  where conversation_id=p_conversation_id and user_id=auth.uid() limit 1;
  if v_type='channel' and v_role in ('admin','publisher','moderator') then return v_role; end if;
  if v_type='group' and v_role in ('admin','moderator') then return v_role; end if;

  -- Older group admin assignments may exist only in conversation_members.
  select role into v_role from public.conversation_members
  where conversation_id=p_conversation_id and user_id=auth.uid() limit 1;
  if v_type='group' and v_role in ('admin','moderator','member') then return v_role; end if;
  if v_type='channel' and v_role in ('member','subscriber') then return 'subscriber'; end if;
  return null;
end;
$function$;
revoke all on function public.conversation_actor_role(uuid,uuid) from public,anon,authenticated;
grant execute on function public.conversation_actor_role(uuid,uuid) to authenticated,service_role;

-- The three per-message switches on conversations are the canonical source
-- of truth. group_settings is synchronized below, but stale rows must never
-- override a manager's latest saved settings.
create or replace function private.can_send_conversation_message(
  p_chat_id uuid,
  p_user_id uuid,
  p_message_type text
) returns boolean
language plpgsql stable security definer
set search_path=''
as $function$
declare
  v_type text; v_owner uuid; v_role text; v_member_role text;
  v_kind text:=lower(coalesce(p_message_type,'text'));
  v_allowed boolean;
  v_permission text;
begin
  if p_chat_id is null or p_user_id is null or p_user_id is distinct from auth.uid() then return false; end if;
  select c.type,c.created_by into v_type,v_owner
  from public.conversations c where c.id=p_chat_id;
  if not found then return false; end if;
  if v_type not in ('group','channel') then return false; end if;
  if exists(select 1 from public.group_banned_members
    where conversation_id=p_chat_id and user_id=p_user_id) then return false; end if;

  if p_user_id=v_owner then return true; end if;

  select ca.role into v_role from public.conversation_admins ca
  where ca.conversation_id=p_chat_id and ca.user_id=p_user_id limit 1;
  select cm.role into v_member_role from public.conversation_members cm
  where cm.conversation_id=p_chat_id and cm.user_id=p_user_id limit 1;

  if v_type='group' then
    -- Prefer explicit staff registry, but repair-compatible fallback to legacy
    -- role values stored directly on conversation_members.
    if v_role='admin' or v_member_role='admin' then return true; end if;
    if v_role='moderator' or v_member_role='moderator' then
      v_role:='moderator';
    elsif v_member_role='member' then
      v_role:='member';
    else
      return false;
    end if;

    if v_role not in ('member','moderator') then return false; end if;
    if exists(select 1 from public.conversations c
      where c.id=p_chat_id and c.only_admins_can_post=true) then return false; end if;

    if v_kind in ('sticker','stickers','gif','giphy','animation') then
      v_allowed:=(select coalesce(c.group_allow_member_stickers_gifs,true)
        from public.conversations c where c.id=p_chat_id);
      v_permission:='send_stickers';
    elsif v_kind in ('image','photo','video','short_video','audio','voice','file','document','attachment') then
      v_allowed:=(select coalesce(c.group_allow_member_media,true)
        from public.conversations c where c.id=p_chat_id);
      v_permission:='send_media';
    else
      v_allowed:=(select coalesce(c.group_allow_member_text,true)
        from public.conversations c where c.id=p_chat_id);
      v_permission:='send_messages';
    end if;
    return coalesce(v_allowed,false);
  end if;

  -- Channels remain publisher-only. A two-way discussion does not grant
  -- permission to publish to the channel feed.
  if v_role='admin' then return true; end if;
  if v_role<>'publisher' then return false; end if;
  if v_kind in ('sticker','stickers','gif','giphy','animation') then
    v_permission:='send_media';
  elsif v_kind in ('image','photo','video','short_video','audio','voice','file','document','attachment') then
    v_permission:='send_media';
  else
    v_permission:='send_messages';
  end if;
  select cs.enabled into v_allowed from public.channel_settings cs
  where cs.chat_id=p_chat_id and cs.permission_code=v_permission;
  if found and not coalesce(v_allowed,false) then return false; end if;
  select rp.enabled into v_allowed from public.conversation_role_permissions rp
  where rp.conversation_id=p_chat_id and rp.role='publisher'
    and rp.permission_key=v_permission limit 1;
  if found and not coalesce(v_allowed,false) then return false; end if;
  return true;
end;
$function$;
revoke all on function private.can_send_conversation_message(uuid,uuid,text) from public,anon;
grant execute on function private.can_send_conversation_message(uuid,uuid,text) to authenticated;

-- Repair the three group posting rows to match the actual switches already
-- shown and saved by GroupManagementPage.
insert into public.group_settings(chat_id,permission_code,enabled,set_by,updated_at)
select c.id,p.permission_code,
  case when c.only_admins_can_post then false else p.enabled end,
  c.created_by,now()
from public.conversations c
cross join lateral (values
  ('send_messages',coalesce(c.group_allow_member_text,true)),
  ('send_media',coalesce(c.group_allow_member_media,true)),
  ('send_stickers',coalesce(c.group_allow_member_stickers_gifs,true))
) p(permission_code,enabled)
where c.type='group'
on conflict(chat_id,permission_code) do update
set enabled=excluded.enabled,updated_at=now();

-- Legacy global switch and the three granular switches must not contradict.
create or replace function private.sync_group_global_posting_switch()
returns trigger language plpgsql set search_path=''
as $function$
begin
  if new.type='group'
     and new.only_admins_can_post is distinct from old.only_admins_can_post
     and new.group_allow_member_text is not distinct from old.group_allow_member_text
     and new.group_allow_member_media is not distinct from old.group_allow_member_media
     and new.group_allow_member_stickers_gifs is not distinct from old.group_allow_member_stickers_gifs then
    new.group_allow_member_text:=not new.only_admins_can_post;
    new.group_allow_member_media:=not new.only_admins_can_post;
    new.group_allow_member_stickers_gifs:=not new.only_admins_can_post;
  end if;
  return new;
end;
$function$;
drop trigger if exists sync_group_global_posting_switch on public.conversations;
create trigger sync_group_global_posting_switch
before update of only_admins_can_post,group_allow_member_text,group_allow_member_media,group_allow_member_stickers_gifs
on public.conversations for each row execute function private.sync_group_global_posting_switch();

create or replace function public.set_group_posting_rules(
  p_conversation_id uuid,
  p_allow_member_text boolean,
  p_allow_member_media boolean,
  p_allow_member_stickers_gifs boolean
) returns void
language plpgsql security definer set search_path='public','private'
as $function$
declare v_role text; v_text boolean:=coalesce(p_allow_member_text,true);
  v_media boolean:=coalesce(p_allow_member_media,true);
  v_stickers boolean:=coalesce(p_allow_member_stickers_gifs,true);
begin
  if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  if not exists(select 1 from public.conversations where id=p_conversation_id and type='group') then
    raise exception using errcode='22023',message='group_not_found';
  end if;
  v_role:=public.conversation_actor_role(p_conversation_id,auth.uid());
  if v_role not in ('owner','admin') then
    raise exception using errcode='42501',message='group_settings_not_permitted';
  end if;

  update public.conversations set
    group_allow_member_text=v_text,
    group_allow_member_media=v_media,
    group_allow_member_stickers_gifs=v_stickers,
    only_admins_can_post=not (v_text or v_media or v_stickers)
  where id=p_conversation_id and type='group';

  insert into public.group_settings(chat_id,permission_code,enabled,set_by,updated_at)
  values
    (p_conversation_id,'send_messages',v_text,auth.uid(),now()),
    (p_conversation_id,'send_media',v_media,auth.uid(),now()),
    (p_conversation_id,'send_stickers',v_stickers,auth.uid(),now())
  on conflict(chat_id,permission_code) do update
    set enabled=excluded.enabled,set_by=auth.uid(),updated_at=now();

  update public.conversation_settings set
    who_can_send_messages=case when v_text then 'all_members'::public.conversation_actor_scope
      else 'admins_only'::public.conversation_actor_scope end,
    updated_by=auth.uid(),updated_at=now()
  where conversation_id=p_conversation_id;

  insert into public.group_audit_logs(conversation_id,actor_id,action,details)
  values(p_conversation_id,auth.uid(),'group_posting_rules_changed',
    jsonb_build_object('allow_member_text',v_text,'allow_member_media',v_media,
      'allow_member_stickers_gifs',v_stickers));
  insert into public.conversation_security_audit(conversation_id,actor_id,action,details)
  values(p_conversation_id,auth.uid(),'group_posting_rules_changed',
    jsonb_build_object('allow_member_text',v_text,'allow_member_media',v_media,
      'allow_member_stickers_gifs',v_stickers));
end;
$function$;
revoke all on function public.set_group_posting_rules(uuid,boolean,boolean,boolean) from public,anon;
grant execute on function public.set_group_posting_rules(uuid,boolean,boolean,boolean) to authenticated;

-- One decision for UI access snapshots, INSERT RLS, and the message trigger.
create or replace function public.get_conversation_access(p_conversation_id uuid)
returns jsonb language plpgsql stable security definer set search_path=public,private
as $function$
declare v_type text; v_role text; v_uid uuid:=auth.uid(); v_comments_enabled boolean;
begin
  if v_uid is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  select type into v_type from public.conversations where id=p_conversation_id;
  v_role:=public.conversation_actor_role(p_conversation_id,v_uid);
  if v_role is null then raise exception using errcode='42501',message='not_a_member'; end if;
  select comments_enabled into v_comments_enabled from public.conversation_settings
    where conversation_id=p_conversation_id;
  return jsonb_build_object(
    'type',v_type,'role',v_role,'comments_enabled',coalesce(v_comments_enabled,false),
    'permissions',jsonb_build_object(
      'send_messages',case when v_type='group'
        then private.can_send_conversation_message(p_conversation_id,v_uid,'text')
        else private.has_conversation_permission(p_conversation_id,'SEND_MESSAGE'::public.conversation_permission_v2,v_uid) end,
      'send_media',case when v_type='group'
        then private.can_send_conversation_message(p_conversation_id,v_uid,'image')
        else private.has_conversation_permission(p_conversation_id,'SEND_MEDIA'::public.conversation_permission_v2,v_uid) end,
      'send_stickers_gifs',case when v_type='group'
        then private.can_send_conversation_message(p_conversation_id,v_uid,'sticker')
        else private.has_conversation_permission(p_conversation_id,'SEND_MEDIA'::public.conversation_permission_v2,v_uid) end,
      'add_members',private.has_conversation_permission(p_conversation_id,'ADD_MEMBER'::public.conversation_permission_v2,v_uid),
      'create_invite_link',private.has_conversation_permission(p_conversation_id,'CREATE_INVITE_LINK'::public.conversation_permission_v2,v_uid),
      'revoke_invite_link',private.has_conversation_permission(p_conversation_id,'REVOKE_INVITE_LINK'::public.conversation_permission_v2,v_uid),
      'pin_messages',private.has_conversation_permission(p_conversation_id,'PIN_MESSAGE'::public.conversation_permission_v2,v_uid),
      'delete_messages',private.has_conversation_permission(p_conversation_id,'DELETE_ANY_MESSAGE'::public.conversation_permission_v2,v_uid),
      'edit_group_info',private.has_conversation_permission(p_conversation_id,'EDIT_GROUP_INFO'::public.conversation_permission_v2,v_uid),
      'manage_admins',private.has_conversation_permission(p_conversation_id,'MANAGE_ADMINS'::public.conversation_permission_v2,v_uid),
      'mute_members',private.has_conversation_permission(p_conversation_id,'MUTE_MEMBER'::public.conversation_permission_v2,v_uid),
      'ban_members',private.has_conversation_permission(p_conversation_id,'BAN_MEMBER'::public.conversation_permission_v2,v_uid),
      'view_members',private.has_conversation_permission(p_conversation_id,'VIEW_MEMBERS'::public.conversation_permission_v2,v_uid),
      'react',private.has_conversation_permission(p_conversation_id,'REACT'::public.conversation_permission_v2,v_uid),
      'comment',private.has_conversation_permission(p_conversation_id,'COMMENT'::public.conversation_permission_v2,v_uid),
      'approve_join',public.has_conversation_permission(p_conversation_id,'approve_join',v_uid),
      'mention_all',public.has_conversation_permission(p_conversation_id,'mention_all',v_uid)
    )
  );
end;
$function$;
revoke all on function public.get_conversation_access(uuid) from public,anon;
grant execute on function public.get_conversation_access(uuid) to authenticated;

-- RLS and trigger call exactly the same server-side decision.
drop policy if exists messages_insert_member on public.messages;
create policy messages_insert_member on public.messages
for insert to authenticated
with check (
  sender_id=(select auth.uid())
  and (
    exists(select 1 from public.conversation_members cm
      where cm.conversation_id=messages.conversation_id and cm.user_id=(select auth.uid()))
    or exists(select 1 from public.conversations c
      where c.id=messages.conversation_id and c.created_by=(select auth.uid()))
    or exists(select 1 from public.conversation_admins ca
      where ca.conversation_id=messages.conversation_id and ca.user_id=(select auth.uid()))
  )
  and exists(
    select 1 from public.conversations c
    where c.id=messages.conversation_id
      and (
        (c.type='direct' and (
          private.conversation_has_prior_messages(c.id)
          or exists(
            select 1 from public.conversation_members peer
            join public.friend_requests fr on fr.status='accepted'
              and ((fr.requester_id=(select auth.uid()) and fr.recipient_id=peer.user_id)
                or (fr.requester_id=peer.user_id and fr.recipient_id=(select auth.uid())))
            where peer.conversation_id=c.id and peer.user_id<>(select auth.uid())
          )
        ))
        or (c.type in ('group','channel') and
          private.can_send_conversation_message(c.id,(select auth.uid()),messages.message_type))
      )
  )
);

create or replace function private."checkSendPermission"()
returns trigger language plpgsql security definer set search_path=''
as $function$
declare v_type text; v_uid uuid:=auth.uid();
begin
  if current_setting('request.jwt.claim.role',true)='service_role' then return new; end if;
  if v_uid is null or new.sender_id is distinct from v_uid then
    raise exception using errcode='42501',message='send_permission_denied';
  end if;
  select type into v_type from public.conversations where id=new.conversation_id;
  if not found then raise exception using errcode='42501',message='conversation_not_found'; end if;
  if v_type in ('group','channel') and
     not private.can_send_conversation_message(new.conversation_id,v_uid,new.message_type) then
    if v_type='channel' then
      raise exception using errcode='42501',message='channel_publisher_only';
    else
      raise exception using errcode='42501',message='group_send_permission_denied';
    end if;
  end if;
  return new;
end;
$function$;

drop trigger if exists a_enforce_conversation_posting_rules on public.messages;
drop trigger if exists a_check_send_permission on public.messages;
drop trigger if exists enforce_conversation_posting_rules on public.messages;
drop trigger if exists check_send_permission on public.messages;
create trigger a_check_send_permission
before insert on public.messages
for each row execute function private."checkSendPermission"();

commit;
