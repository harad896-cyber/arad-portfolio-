
begin;

-- Keep the existing type contract: direct/saved chats remain valid, while every
-- group/channel must carry an explicit, non-null and constrained type.
alter table public.conversations
  alter column type set not null;
do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid='public.conversations'::regclass
      and conname='conversations_type_check'
  ) then
    alter table public.conversations add constraint conversations_type_check
      check (type in ('direct','group','channel','saved'));
  end if;
end $$;

-- Backfill explicit per-group defaults from the legacy switches without
-- overwriting any newer, already-configured permission rows.
insert into public.group_settings(chat_id,permission_code,enabled,set_by,updated_at)
select c.id, p.permission_code, p.enabled, c.created_by, now()
from public.conversations c
cross join lateral (values
  ('send_messages',coalesce(c.group_allow_member_text,true)),
  ('send_media',coalesce(c.group_allow_member_media,true)),
  ('send_stickers',coalesce(c.group_allow_member_stickers_gifs,true))
) as p(permission_code,enabled)
where c.type='group'
on conflict(chat_id,permission_code) do nothing;

-- New groups receive the same safe defaults immediately.
create or replace function private.seed_group_send_settings()
returns trigger
language plpgsql
security definer
set search_path=''
as $$
begin
  if new.type='group' then
    insert into public.group_settings(chat_id,permission_code,enabled,set_by)
    values
      (new.id,'send_messages',coalesce(new.group_allow_member_text,true),new.created_by),
      (new.id,'send_media',coalesce(new.group_allow_member_media,true),new.created_by),
      (new.id,'send_stickers',coalesce(new.group_allow_member_stickers_gifs,true),new.created_by)
    on conflict(chat_id,permission_code) do nothing;
  end if;
  return new;
end;
$$;
drop trigger if exists seed_group_send_settings on public.conversations;
create trigger seed_group_send_settings
after insert on public.conversations
for each row execute function private.seed_group_send_settings();

-- One authoritative decision function shared by the INSERT trigger and RLS.
create or replace function private.can_send_conversation_message(
  p_chat_id uuid,
  p_user_id uuid,
  p_message_type text
)
returns boolean
language plpgsql
stable
security definer
set search_path=''
as $$
declare
  v_type text;
  v_role text;
  v_permission text;
  v_enabled boolean;
  v_legacy_enabled boolean;
begin
  if p_chat_id is null or p_user_id is null then return false; end if;

  select c.type into v_type
  from public.conversations c
  where c.id=p_chat_id;

  if not found or v_type not in ('group','channel') then
    return false;
  end if;

  v_role:=public.conversation_actor_role(p_chat_id,p_user_id);
  if v_role is null then return false; end if;

  v_permission:=case
    when lower(coalesce(p_message_type,'text')) in
      ('sticker','stickers','gif','giphy','animation') then 'send_stickers'
    when lower(coalesce(p_message_type,'text')) in
      ('image','photo','video','short_video','audio','voice','file','document','attachment')
      then 'send_media'
    else 'send_messages'
  end;

  -- CHANNEL: never infer publishing rights from two_way/comments.
  -- Owner/admin always publish. Publisher may publish only when its specific
  -- publishing switch is enabled. Subscriber and legacy moderator are denied.
  if v_type='channel' then
    if v_role in ('owner','admin') then return true; end if;
    if v_role<>'publisher' then return false; end if;

    if v_permission='send_stickers' then v_permission:='send_media'; end if;

    select cs.enabled into v_enabled
    from public.channel_settings cs
    where cs.chat_id=p_chat_id and cs.permission_code=v_permission;

    if found and not coalesce(v_enabled,false) then return false; end if;

    select rp.enabled into v_enabled
    from public.conversation_role_permissions rp
    where rp.conversation_id=p_chat_id
      and rp.role='publisher'
      and rp.permission_key=v_permission
    limit 1;

    if found and not coalesce(v_enabled,false) then return false; end if;
    return true;
  end if;

  -- GROUP: owner/admin bypass member switches. Every other real group role
  -- (member, and retained legacy moderator) follows the independent switch.
  if v_role in ('owner','admin') then return true; end if;
  if v_role not in ('member','moderator') then return false; end if;

  select gs.enabled into v_enabled
  from public.group_settings gs
  where gs.chat_id=p_chat_id and gs.permission_code=v_permission;

  if found then
    return coalesce(v_enabled,false);
  end if;

  -- Compatibility fallback for groups created before settings were backfilled.
  select
    case v_permission
      when 'send_messages' then coalesce(c.group_allow_member_text,true)
      when 'send_media' then coalesce(c.group_allow_member_media,true)
      when 'send_stickers' then coalesce(c.group_allow_member_stickers_gifs,true)
      else false
    end
  into v_legacy_enabled
  from public.conversations c
  where c.id=p_chat_id and c.type='group';

  return coalesce(v_legacy_enabled,false);
end;
$$;

-- Named send middleware: every message INSERT for a group/channel must pass
-- the same decision as RLS. Direct chats retain their existing direct-chat flow.
create or replace function private."checkSendPermission"()
returns trigger
language plpgsql
security definer
set search_path=''
as $$
declare
  v_type text;
  v_user_id uuid:=auth.uid();
begin
  if current_setting('request.jwt.claim.role',true)='service_role' then
    return new;
  end if;

  if v_user_id is null or new.sender_id is distinct from v_user_id then
    raise exception using errcode='42501',message='send_permission_denied';
  end if;

  select c.type into v_type
  from public.conversations c
  where c.id=new.conversation_id;

  if not found then
    raise exception using errcode='42501',message='conversation_not_found';
  end if;

  if v_type in ('group','channel') then
    if not private.can_send_conversation_message(
      new.conversation_id,v_user_id,new.message_type
    ) then
      if v_type='channel' then
        raise exception using errcode='42501',message='channel_publisher_only';
      else
        raise exception using errcode='42501',message='group_send_permission_denied';
      end if;
    end if;
  end if;

  return new;
end;
$$;

drop trigger if exists a_enforce_conversation_posting_rules on public.messages;
drop trigger if exists a_check_send_permission on public.messages;
create trigger a_check_send_permission
before insert on public.messages
for each row execute function private."checkSendPermission"();

-- RLS must use the exact same group/channel authorization decision.
drop policy if exists messages_insert_member on public.messages;
create policy messages_insert_member on public.messages
for insert to authenticated
with check (
  sender_id=(select auth.uid())
  and exists (
    select 1 from public.conversation_members cm
    where cm.conversation_id=messages.conversation_id
      and cm.user_id=(select auth.uid())
  )
  and exists (
    select 1
    from public.conversations c
    where c.id=messages.conversation_id
      and (
        (
          c.type='direct'
          and (
            private.conversation_has_prior_messages(c.id)
            or exists (
              select 1
              from public.conversation_members peer
              join public.friend_requests fr
                on fr.status='accepted'
               and (
                 (fr.requester_id=(select auth.uid()) and fr.recipient_id=peer.user_id)
                 or
                 (fr.requester_id=peer.user_id and fr.recipient_id=(select auth.uid()))
               )
              where peer.conversation_id=c.id
                and peer.user_id<>(select auth.uid())
            )
          )
        )
        or (
          c.type in ('group','channel')
          and private.can_send_conversation_message(
            c.id,(select auth.uid()),messages.message_type
          )
        )
      )
  )
);

-- Keep the old group-settings RPC and the new independent settings table in sync.
create or replace function public.set_group_posting_rules(
  p_conversation_id uuid,
  p_allow_member_text boolean,
  p_allow_member_media boolean,
  p_allow_member_stickers_gifs boolean
)
returns void
language plpgsql
security definer
set search_path='public','private'
as $$
declare
  v_role text;
  v_text boolean:=coalesce(p_allow_member_text,true);
  v_media boolean:=coalesce(p_allow_member_media,true);
  v_stickers boolean:=coalesce(p_allow_member_stickers_gifs,true);
begin
  if auth.uid() is null then
    raise exception using errcode='42501',message='not_authenticated';
  end if;

  if not exists(select 1 from public.conversations where id=p_conversation_id and type='group') then
    raise exception using errcode='22023',message='group_not_found';
  end if;

  v_role:=public.conversation_actor_role(p_conversation_id,auth.uid());
  if v_role not in ('owner','admin') or not private.has_conversation_permission(
    p_conversation_id,'EDIT_GROUP_INFO'::public.conversation_permission_v2,auth.uid()
  ) then
    raise exception using errcode='42501',message='group_settings_not_permitted';
  end if;

  update public.conversations
  set group_allow_member_text=v_text,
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

  update public.conversation_settings
  set who_can_send_messages=case when v_text
      then 'all_members'::public.conversation_actor_scope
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
$$;

-- Independent permission switch RPC also updates legacy columns used by older
-- Flutter screens, preventing the UI and database from drifting apart.
create or replace function public.set_chat_permission_setting(
  p_chat_id uuid,
  p_permission_code text,
  p_enabled boolean
)
returns void
language plpgsql
security definer
set search_path='public','private'
as $$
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
$$;

commit;
