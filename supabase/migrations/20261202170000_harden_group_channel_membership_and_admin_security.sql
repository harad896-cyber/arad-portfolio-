begin;

-- Keep channel subscriptions semantically distinct from group memberships.
update public.conversation_members cm
set role='subscriber'
from public.conversations c
where c.id=cm.conversation_id and c.type='channel' and cm.role='member';

create or replace function private.enforce_conversation_member_role_type()
returns trigger
language plpgsql
security definer
set search_path=''
as $$
declare v_type text;
begin
  select c.type into v_type
  from public.conversations c
  where c.id=new.conversation_id;

  if v_type='group' and new.role='subscriber' then
    raise exception using errcode='23514', message='subscriber_role_not_valid_for_group';
  end if;
  if v_type='channel' and new.role='member' then
    raise exception using errcode='23514', message='member_role_not_valid_for_channel';
  end if;
  return new;
end;
$$;

drop trigger if exists enforce_conversation_member_role_type on public.conversation_members;
create trigger enforce_conversation_member_role_type
before insert or update of conversation_id,role on public.conversation_members
for each row execute function private.enforce_conversation_member_role_type();

-- Direct table writes must never be a shortcut for adding arbitrary members.
drop policy if exists members_insert_creator_or_group_admin on public.conversation_members;
drop policy if exists members_insert_conversation_creator_self on public.conversation_members;
create policy members_insert_conversation_creator_self
on public.conversation_members
for insert to authenticated
with check (
  user_id=(select auth.uid())
  and exists (
    select 1 from public.conversations c
    where c.id=conversation_members.conversation_id
      and c.created_by=(select auth.uid())
      and (
        (c.type='group' and conversation_members.role='member')
        or (c.type='channel' and conversation_members.role='subscriber')
        or (c.type='saved' and conversation_members.role='member')
      )
  )
);

-- Only the owner may grant, change, or revoke administrator roles.
drop policy if exists conversation_admins_insert_owner on public.conversation_admins;
create policy conversation_admins_insert_owner
on public.conversation_admins
for insert to authenticated
with check (
  role='owner'
  and user_id=(select auth.uid())
  and exists (
    select 1 from public.conversations c
    where c.id=conversation_admins.conversation_id
      and c.created_by=(select auth.uid())
  )
);

drop policy if exists conversation_admins_update_owner on public.conversation_admins;
create policy conversation_admins_update_owner
on public.conversation_admins
for update to authenticated
using (
  exists (
    select 1 from public.conversations c
    where c.id=conversation_admins.conversation_id
      and c.created_by=(select auth.uid())
  )
)
with check (
  exists (
    select 1 from public.conversations c
    where c.id=conversation_admins.conversation_id
      and c.created_by=(select auth.uid())
      and (
        (conversation_admins.user_id=(select auth.uid()) and conversation_admins.role='owner')
        or (conversation_admins.user_id<>(select auth.uid()) and conversation_admins.role in ('admin','moderator'))
      )
  )
);

drop policy if exists conversation_admins_delete_owner on public.conversation_admins;
create policy conversation_admins_delete_owner
on public.conversation_admins
for delete to authenticated
using (
  user_id<>(select auth.uid())
  and exists (
    select 1 from public.conversations c
    where c.id=conversation_admins.conversation_id
      and c.created_by=(select auth.uid())
  )
);

-- Public helper RPCs are internal authorization primitives, not client endpoints.
revoke all on function public.has_conversation_permission(uuid,text,uuid) from public, anon, authenticated;
revoke all on function public.conversation_actor_role(uuid,uuid) from public, anon, authenticated;

-- These three are intentional authenticated endpoints; anonymous execution is never allowed.
revoke all on function public.add_conversation_member(uuid,uuid) from public, anon;
grant execute on function public.add_conversation_member(uuid,uuid) to authenticated;
revoke all on function public.search_conversation_addable_users(uuid,text) from public, anon;
grant execute on function public.search_conversation_addable_users(uuid,text) to authenticated;
revoke all on function public.report_conversation(uuid,text,text) from public, anon;
grant execute on function public.report_conversation(uuid,text,text) to authenticated;

-- Add the missing permission to the single authoritative access snapshot.
create or replace function public.get_conversation_access(p_conversation_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path='public','private'
as $$
declare
  v_type text;
  v_role text;
  v_uid uuid:=auth.uid();
  v_comments_enabled boolean;
begin
  if v_uid is null then
    raise exception using errcode='42501',message='not_authenticated';
  end if;
  select type into v_type from public.conversations where id=p_conversation_id;
  v_role:=public.conversation_actor_role(p_conversation_id,v_uid);
  if v_role is null then
    raise exception using errcode='42501',message='not_a_member';
  end if;
  select comments_enabled into v_comments_enabled
  from public.conversation_settings where conversation_id=p_conversation_id;

  return jsonb_build_object(
    'type',v_type,
    'role',v_role,
    'comments_enabled',coalesce(v_comments_enabled,false),
    'permissions',jsonb_build_object(
      'send_messages',private.has_conversation_permission(p_conversation_id,'SEND_MESSAGE'::public.conversation_permission_v2,v_uid),
      'send_media',private.has_conversation_permission(p_conversation_id,'SEND_MEDIA'::public.conversation_permission_v2,v_uid),
      'add_members',private.has_conversation_permission(p_conversation_id,'ADD_MEMBER'::public.conversation_permission_v2,v_uid),
      'create_invite_link',private.has_conversation_permission(p_conversation_id,'CREATE_INVITE_LINK'::public.conversation_permission_v2,v_uid),
      'revoke_invite_link',private.has_conversation_permission(p_conversation_id,'REVOKE_INVITE_LINK'::public.conversation_permission_v2,v_uid),
      'pin_messages',private.has_conversation_permission(p_conversation_id,'PIN_MESSAGE'::public.conversation_permission_v2,v_uid),
      'delete_messages',private.has_conversation_permission(p_conversation_id,'DELETE_ANY_MESSAGE'::public.conversation_permission_v2,v_uid),
      'edit_group_info',private.has_conversation_permission(p_conversation_id,'EDIT_GROUP_INFO'::public.conversation_permission_v2,v_uid),
      'manage_admins',private.has_conversation_permission(p_conversation_id,'MANAGE_ADMINS'::public.conversation_permission_v2,v_uid),
      'mute_members',private.has_conversation_permission(p_conversation_id,'MUTE_MEMBER'::public.conversation_permission_v2,v_uid),
      'ban_members',private.has_conversation_permission(p_conversation_id,'BAN_MEMBER'::public.conversation_permission_v2,v_uid),
      'remove_members',private.has_conversation_permission(p_conversation_id,'BAN_MEMBER'::public.conversation_permission_v2,v_uid),
      'view_members',private.has_conversation_permission(p_conversation_id,'VIEW_MEMBERS'::public.conversation_permission_v2,v_uid),
      'react',private.has_conversation_permission(p_conversation_id,'REACT'::public.conversation_permission_v2,v_uid),
      'comment',private.has_conversation_permission(p_conversation_id,'COMMENT'::public.conversation_permission_v2,v_uid),
      'approve_join',public.has_conversation_permission(p_conversation_id,'approve_join',v_uid),
      'mention_all',public.has_conversation_permission(p_conversation_id,'mention_all',v_uid)
    )
  );
end;
$$;

-- A channel cannot assign group-only roles or give subscribers posting/admin powers.
create or replace function public.set_conversation_role_permission(
  p_conversation_id uuid,p_role text,p_permission text,p_enabled boolean
) returns void
language plpgsql
security definer
set search_path='public','private'
as $$
declare v_type text; v_actor_role text;
begin
  if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  v_actor_role:=public.conversation_actor_role(p_conversation_id,auth.uid());
  if v_actor_role not in ('owner','admin') then
    raise exception using errcode='42501',message='permission_denied';
  end if;
  select type into v_type from public.conversations where id=p_conversation_id;
  if v_type not in ('group','channel') then raise exception 'conversation_not_found'; end if;
  if p_role not in ('admin','moderator','member','subscriber') then raise exception 'invalid_role'; end if;
  if (v_type='group' and p_role='subscriber') or (v_type='channel' and p_role='member') then
    raise exception using errcode='22023',message='role_not_valid_for_conversation_type';
  end if;
  if p_role='admin' and v_actor_role<>'owner' then
    raise exception using errcode='42501',message='only_owner_can_change_admin_permissions';
  end if;
  if v_type='channel' and p_role<>'admin' and p_permission in
    ('send_messages','send_media','add_members','remove_members','create_invite_link',
     'revoke_invite_link','pin_messages','delete_messages','edit_group_info','mention_all',
     'mute_members','ban_members','approve_join') then
    raise exception using errcode='42501',message='channel_admin_permission_only';
  end if;
  if p_permission='delete_messages' and p_role<>'admin' then
    raise exception using errcode='42501',message='delete_any_message_admin_only';
  end if;
  if p_permission not in
    ('send_messages','send_media','add_members','remove_members','create_invite_link',
     'revoke_invite_link','pin_messages','delete_messages','edit_group_info','mention_all',
     'mute_members','ban_members','approve_join','view_members','react','comment') then
    raise exception 'invalid_permission';
  end if;
  insert into public.conversation_role_permissions(conversation_id,role,permission_key,enabled,updated_by,updated_at)
  values(p_conversation_id,p_role,p_permission,p_enabled,auth.uid(),now())
  on conflict(conversation_id,role,permission_key) do update
    set enabled=excluded.enabled,updated_by=auth.uid(),updated_at=now();
  insert into public.conversation_security_audit(conversation_id,actor_id,action,details)
  values(p_conversation_id,auth.uid(),'role_permission_changed',
    jsonb_build_object('role',p_role,'permission',p_permission,'enabled',p_enabled,'conversation_type',v_type));
end;
$$;

create or replace function public.get_conversation_permission_matrix(p_conversation_id uuid)
returns table(role text,permission_key text,enabled boolean)
language plpgsql
stable
security definer
set search_path='public','private'
as $$
declare
  v_type text;
  v_settings public.conversation_settings%rowtype;
  v_role text;
  v_permission text;
  v_value boolean;
begin
  if public.conversation_actor_role(p_conversation_id,auth.uid()) not in ('owner','admin') then
    raise exception using errcode='42501',message='permission_denied';
  end if;
  select type into v_type from public.conversations where id=p_conversation_id;
  select * into v_settings from public.conversation_settings where conversation_id=p_conversation_id;

  for v_role in
    select unnest(case when v_type='group'
      then array['admin','moderator','member']
      else array['admin','moderator','subscriber'] end)
  loop
    for v_permission in select unnest(array[
      'send_messages','send_media','add_members','remove_members','create_invite_link',
      'revoke_invite_link','pin_messages','delete_messages','edit_group_info','mention_all',
      'mute_members','ban_members','approve_join','view_members','react','comment'
    ])
    loop
      select enabled into v_value
      from public.conversation_role_permissions
      where conversation_id=p_conversation_id and role=v_role and permission_key=v_permission;
      if not found then
        v_value:=private.default_role_permission(v_type,v_role,v_permission,v_settings);
      end if;
      if v_type='channel' and v_role<>'admin' and v_permission in
        ('send_messages','send_media','add_members','remove_members','create_invite_link',
         'revoke_invite_link','pin_messages','delete_messages','edit_group_info','mention_all',
         'mute_members','ban_members','approve_join') then
        v_value:=false;
      end if;
      if v_permission='delete_messages' and v_role<>'admin' then v_value:=false; end if;
      return query select v_role,v_permission,coalesce(v_value,false);
    end loop;
  end loop;
end;
$$;

-- Correct the legacy helper and public join flow so channels always receive subscribers.
create or replace function private.add_channel_subscribers_impl(p_conversation_id uuid,p_user_ids uuid[])
returns integer
language plpgsql
security definer
set search_path='pg_catalog','public','private'
as $$
declare v_actor uuid:=auth.uid(); v_added integer:=0; v_target uuid;
begin
  if v_actor is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  if not exists(select 1 from public.conversations where id=p_conversation_id and type='channel') then
    raise exception 'not_channel';
  end if;
  if not private.has_conversation_permission(
    p_conversation_id,'ADD_MEMBER'::public.conversation_permission_v2,v_actor
  ) then raise exception using errcode='42501',message='add_subscribers_not_permitted'; end if;
  if coalesce(cardinality(p_user_ids),0)>50 then raise exception 'too_many_subscribers_per_request'; end if;
  perform private.consume_conversation_rate_limit(p_conversation_id,'add_member',20,3600);
  foreach v_target in array coalesce(p_user_ids,'{}'::uuid[]) loop
    if v_target is null or v_target=v_actor
      or exists(select 1 from public.group_banned_members where conversation_id=p_conversation_id and user_id=v_target)
      or not exists(select 1 from public.profiles where id=v_target) then
      continue;
    end if;
    insert into public.conversation_members(conversation_id,user_id,role)
    values(p_conversation_id,v_target,'subscriber') on conflict do nothing;
    if found then
      v_added:=v_added+1;
      insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id)
      values(p_conversation_id,v_actor,'channel_subscriber_added',v_target);
    end if;
  end loop;
  return v_added;
end;
$$;

create or replace function public.join_public_conversation(p_username text)
returns uuid
language plpgsql
security definer
set search_path='public'
as $$
declare
  cid uuid;
  ctype text;
  needs_approval boolean;
  affected integer:=0;
  clean_username text:=lower(replace(trim(coalesce(p_username,'')),'@',''));
begin
  if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  if clean_username='' then raise exception 'username_required'; end if;

  select id,type,coalesce(join_approval,false)
  into cid,ctype,needs_approval
  from public.conversations
  where is_public=true and type in ('group','channel') and lower(username)=clean_username
  limit 1;

  if cid is null then raise exception 'public_conversation_not_found'; end if;
  if exists(select 1 from public.conversation_members where conversation_id=cid and user_id=auth.uid()) then
    return cid;
  end if;
  if exists(select 1 from public.group_banned_members where conversation_id=cid and user_id=auth.uid()) then
    raise exception using errcode='42501',message='banned';
  end if;

  if needs_approval and ctype='channel' then
    insert into public.conversation_join_requests(conversation_id,user_id,status)
    values(cid,auth.uid(),'pending')
    on conflict(conversation_id,user_id) do update
      set status='pending',invite_link_id=null,created_at=now(),reviewed_by=null,reviewed_at=null;
    insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id,details)
    values(cid,auth.uid(),'channel_join_requested_by_username',auth.uid(),
      jsonb_build_object('source','public_username','username',clean_username));
    return cid;
  end if;

  if needs_approval and ctype='group' then
    insert into public.group_join_requests(conversation_id,user_id,invite_id)
    values(cid,auth.uid(),null)
    on conflict(conversation_id,user_id,status) do nothing;
    get diagnostics affected=row_count;
    if affected>0 then
      insert into public.group_audit_logs(conversation_id,actor_id,action,target_user_id,details)
      values(cid,auth.uid(),'join_requested_by_public_username',auth.uid(),
        jsonb_build_object('source','public_username','username',clean_username));
      insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id,details)
      values(cid,auth.uid(),'group_join_requested_by_username',auth.uid(),
        jsonb_build_object('source','public_username','username',clean_username));
    end if;
    return cid;
  end if;

  insert into public.conversation_members(conversation_id,user_id,role)
  values(cid,auth.uid(),case when ctype='channel' then 'subscriber' else 'member' end)
  on conflict(conversation_id,user_id) do nothing;
  get diagnostics affected=row_count;
  if affected>0 then
    insert into public.group_audit_logs(conversation_id,actor_id,action,target_user_id,details)
    values(cid,auth.uid(),'joined_by_public_username',auth.uid(),
      jsonb_build_object('source','public_username','username',clean_username,'type',ctype));
    insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id,details)
    values(cid,auth.uid(),'joined_by_public_username',auth.uid(),
      jsonb_build_object('source','public_username','username',clean_username,'type',ctype));
  end if;
  return cid;
end;
$$;

create or replace function public.set_group_member_role(p_conversation_id uuid,p_user_id uuid,p_role text)
returns void
language plpgsql
security definer
set search_path='public','private'
as $$
begin
  if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  if not exists(select 1 from public.conversations where id=p_conversation_id and type='group') then
    raise exception 'not_group';
  end if;
  if not private.has_conversation_permission(p_conversation_id,'MANAGE_ADMINS'::public.conversation_permission_v2,auth.uid()) then
    raise exception using errcode='42501',message='owner_only';
  end if;
  if p_role not in ('member','moderator','admin') then raise exception 'invalid_role'; end if;
  if exists(select 1 from public.conversations where id=p_conversation_id and created_by=p_user_id) then
    raise exception 'cannot_change_owner';
  end if;
  update public.conversation_members set role=p_role
  where conversation_id=p_conversation_id and user_id=p_user_id;
  if not found then raise exception 'member_not_found'; end if;
  if p_role='admin' then
    insert into public.conversation_admins(conversation_id,user_id,role)
    values(p_conversation_id,p_user_id,'admin')
    on conflict(conversation_id,user_id) do update set role='admin';
    insert into public.group_admin_permissions(conversation_id,user_id)
    values(p_conversation_id,p_user_id) on conflict do nothing;
  else
    delete from public.conversation_admins where conversation_id=p_conversation_id and user_id=p_user_id;
  end if;
  insert into public.group_audit_logs(conversation_id,actor_id,action,target_user_id,details)
  values(p_conversation_id,auth.uid(),case when p_role='admin' then 'admin_promoted' when p_role='member' then 'admin_demoted' else 'moderator_assigned' end,p_user_id,jsonb_build_object('role',p_role));
  insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id,details)
  values(p_conversation_id,auth.uid(),'role_changed',p_user_id,jsonb_build_object('role',p_role));
end;
$$;

create or replace function public.ban_group_member(p_conversation_id uuid,p_user_id uuid,p_reason text default null)
returns void
language plpgsql
security definer
set search_path='public','private'
as $$
begin
  if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  if not exists(select 1 from public.conversations where id=p_conversation_id and type='group') then
    raise exception 'not_group';
  end if;
  if not private.has_conversation_permission(p_conversation_id,'BAN_MEMBER'::public.conversation_permission_v2,auth.uid()) then
    raise exception using errcode='42501',message='ban_member_not_permitted';
  end if;
  if exists(select 1 from public.conversations where id=p_conversation_id and created_by=p_user_id) then
    raise exception 'cannot_ban_owner';
  end if;
  if p_user_id=auth.uid() then raise exception 'cannot_ban_self'; end if;
  if not exists(select 1 from public.conversation_members where conversation_id=p_conversation_id and user_id=p_user_id) then
    raise exception 'member_not_found';
  end if;
  insert into public.group_banned_members(conversation_id,user_id,banned_by,reason)
  values(p_conversation_id,p_user_id,auth.uid(),nullif(trim(coalesce(p_reason,'')),''))
  on conflict(conversation_id,user_id) do update
    set banned_by=excluded.banned_by,reason=excluded.reason,created_at=now();
  delete from public.conversation_members where conversation_id=p_conversation_id and user_id=p_user_id;
  delete from public.conversation_admins where conversation_id=p_conversation_id and user_id=p_user_id;
  insert into public.group_audit_logs(conversation_id,actor_id,action,target_user_id)
  values(p_conversation_id,auth.uid(),'member_banned',p_user_id);
  insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id,details)
  values(p_conversation_id,auth.uid(),'member_banned',p_user_id,jsonb_build_object('reason',p_reason));
end;
$$;

create or replace function public.unban_group_member(p_conversation_id uuid,p_user_id uuid)
returns void
language plpgsql
security definer
set search_path='public'
as $$
begin
  if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  if not exists(select 1 from public.conversations where id=p_conversation_id and type='group') then
    raise exception 'not_group';
  end if;
  if not public.has_group_admin_permission(p_conversation_id,'can_remove_members') then
    raise exception using errcode='42501',message='remove_members_not_permitted';
  end if;
  delete from public.group_banned_members where conversation_id=p_conversation_id and user_id=p_user_id;
  if found then
    insert into public.group_audit_logs(conversation_id,actor_id,action,target_user_id)
    values(p_conversation_id,auth.uid(),'member_unbanned',p_user_id);
    insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id)
    values(p_conversation_id,auth.uid(),'member_unbanned',p_user_id);
  end if;
end;
$$;

create or replace function public.review_group_join_request(p_request_id uuid,p_approve boolean)
returns uuid
language plpgsql
security definer
set search_path='public'
as $$
declare r public.group_join_requests%rowtype; cid uuid; inserted_count integer:=0; event_action text;
begin
  if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  select * into r from public.group_join_requests where id=p_request_id for update;
  if r.id is null then raise exception 'request_not_found'; end if;
  if not exists(select 1 from public.conversations where id=r.conversation_id and type='group') then
    raise exception 'not_group';
  end if;
  if not public.has_group_admin_permission(r.conversation_id,'can_add_members') then
    raise exception using errcode='42501',message='add_members_not_permitted';
  end if;
  if r.status<>'pending' then return r.conversation_id; end if;
  cid:=r.conversation_id;

  if p_approve then
    if exists(select 1 from public.group_banned_members where conversation_id=cid and user_id=r.user_id) then
      raise exception using errcode='42501',message='user_banned';
    end if;
    insert into public.conversation_members(conversation_id,user_id,role)
    values(cid,r.user_id,'member') on conflict do nothing;
    get diagnostics inserted_count=row_count;
    if inserted_count>0 then
      if r.invite_id is not null then event_action:='joined_by_link';
      elsif exists(select 1 from public.group_audit_logs where conversation_id=cid and target_user_id=r.user_id and action='join_requested_by_public_username') then
        event_action:='joined_by_public_username';
      else event_action:='joined_after_approval'; end if;
      insert into public.group_audit_logs(conversation_id,actor_id,action,target_user_id,details)
      values(cid,auth.uid(),event_action,r.user_id,jsonb_build_object('source',event_action,'approved',true));
    end if;
    update public.group_join_requests set status='approved',reviewed_by=auth.uid(),reviewed_at=now() where id=r.id;
  else
    update public.group_join_requests set status='rejected',reviewed_by=auth.uid(),reviewed_at=now() where id=r.id;
  end if;
  insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id,details)
  values(cid,auth.uid(),case when p_approve then 'legacy_group_join_approved' else 'legacy_group_join_rejected' end,r.user_id,jsonb_build_object('request_id',r.id));
  return cid;
end;
$$;

create or replace function public.review_conversation_join_request(p_request_id uuid,p_approve boolean)
returns void
language plpgsql
security definer
set search_path='public','private'
as $$
declare v_request public.conversation_join_requests%rowtype; v_type text;
begin
  if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  select * into v_request from public.conversation_join_requests where id=p_request_id for update;
  if not found then raise exception 'request_not_found'; end if;
  if v_request.status<>'pending' then raise exception 'request_not_pending'; end if;
  if not public.has_conversation_permission(v_request.conversation_id,'approve_join',auth.uid()) then
    raise exception using errcode='42501',message='approve_join_not_permitted';
  end if;
  if p_approve and exists(select 1 from public.group_banned_members where conversation_id=v_request.conversation_id and user_id=v_request.user_id) then
    raise exception using errcode='42501',message='user_banned';
  end if;
  select type into v_type from public.conversations where id=v_request.conversation_id;
  if v_type not in ('group','channel') then raise exception 'conversation_not_found'; end if;
  update public.conversation_join_requests
  set status=case when p_approve then 'approved' else 'rejected' end,
      reviewed_by=auth.uid(),reviewed_at=now()
  where id=p_request_id;
  if p_approve then
    insert into public.conversation_members(conversation_id,user_id,role)
    values(v_request.conversation_id,v_request.user_id,case when v_type='channel' then 'subscriber' else 'member' end)
    on conflict(conversation_id,user_id) do nothing;
  end if;
  insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id,details)
  values(v_request.conversation_id,auth.uid(),
    case when p_approve then 'join_request_approved' else 'join_request_rejected' end,
    v_request.user_id,jsonb_build_object('request_id',p_request_id,'type',v_type));
end;
$$;

-- Reports and settings are never readable to anonymous clients.
drop policy if exists conversation_reports_reporter_read on public.conversation_reports;
create policy conversation_reports_reporter_read
on public.conversation_reports for select to authenticated
using (reporter_id=(select auth.uid()));
revoke select on public.conversation_reports from anon;
revoke select on public.conversation_settings from anon;

-- Indexes for the conversation-management hot paths and FK lookups.
create index if not exists conversation_action_limits_conversation_idx
  on public.conversation_action_limits(conversation_id);
create index if not exists conversation_invite_links_created_by_idx
  on public.conversation_invite_links(created_by);
create index if not exists conversation_invite_links_active_created_idx
  on public.conversation_invite_links(conversation_id,created_at desc)
  where revoked_at is null;
create index if not exists conversation_join_requests_invite_link_idx
  on public.conversation_join_requests(invite_link_id);
create index if not exists conversation_join_requests_reviewed_by_idx
  on public.conversation_join_requests(reviewed_by);
create index if not exists conversation_join_requests_user_idx
  on public.conversation_join_requests(user_id);
create index if not exists conversation_join_requests_pending_created_idx
  on public.conversation_join_requests(conversation_id,status,created_at);
create index if not exists conversation_permission_overrides_user_idx
  on public.conversation_permission_overrides(user_id);
create index if not exists conversation_permission_overrides_updated_by_idx
  on public.conversation_permission_overrides(updated_by);
create index if not exists conversation_reports_conversation_idx
  on public.conversation_reports(conversation_id);
create index if not exists conversation_reports_reporter_idx
  on public.conversation_reports(reporter_id);
create index if not exists conversation_role_permissions_updated_by_idx
  on public.conversation_role_permissions(updated_by);
create index if not exists conversation_security_audit_actor_idx
  on public.conversation_security_audit(actor_id);
create index if not exists channel_post_comments_conversation_idx
  on public.channel_post_comments(conversation_id);
create index if not exists channel_post_comments_user_idx
  on public.channel_post_comments(user_id);

commit;