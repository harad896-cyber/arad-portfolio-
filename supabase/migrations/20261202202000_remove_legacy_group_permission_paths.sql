begin;

create or replace function private.clear_conversation_avatar_impl(p_conversation_id uuid)
returns boolean
language plpgsql
security definer
set search_path='pg_catalog','public','private'
as $$
declare v_actor uuid:=auth.uid(); v_type text;
begin
  if v_actor is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  select c.type into v_type from public.conversations c where c.id=p_conversation_id for update;
  if not found or v_type not in ('group','channel') then raise exception 'conversation_not_found'; end if;
  if not private.has_conversation_permission(p_conversation_id,'EDIT_GROUP_INFO'::public.conversation_permission_v2,v_actor) then
    raise exception using errcode='42501',message='edit_conversation_info_not_permitted';
  end if;
  update public.conversations set avatar_url=null where id=p_conversation_id;
  insert into public.group_audit_logs(conversation_id,actor_id,action,details)
  values(p_conversation_id,v_actor,'settings_updated',jsonb_build_object('avatar_removed',true));
  insert into public.conversation_security_audit(conversation_id,actor_id,action,details)
  values(p_conversation_id,v_actor,'conversation_avatar_removed',jsonb_build_object('type',v_type));
  return true;
end;
$$;

create or replace function public.unpin_group_message(p_conversation_id uuid,p_message_id uuid)
returns boolean
language plpgsql
security definer
set search_path='public','private'
as $$
begin
  if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  if not exists(select 1 from public.conversations where id=p_conversation_id and type='group') then
    raise exception 'not_group';
  end if;
  if not private.has_conversation_permission(p_conversation_id,'PIN_MESSAGE'::public.conversation_permission_v2,auth.uid()) then
    raise exception using errcode='42501',message='pin_messages_not_permitted';
  end if;
  delete from public.group_pinned_messages where conversation_id=p_conversation_id and message_id=p_message_id;
  if found then
    insert into public.group_audit_logs(conversation_id,actor_id,action,details)
    values(p_conversation_id,auth.uid(),'message_unpinned',jsonb_build_object('message_id',p_message_id));
    insert into public.conversation_security_audit(conversation_id,actor_id,action,details)
    values(p_conversation_id,auth.uid(),'group_message_unpinned',jsonb_build_object('message_id',p_message_id));
  end if;
  return true;
end;
$$;

create or replace function public.unban_group_member(p_conversation_id uuid,p_user_id uuid)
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
set search_path='public','private'
as $$
declare r public.group_join_requests%rowtype; cid uuid; inserted_count integer:=0; event_action text;
begin
  if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  select * into r from public.group_join_requests where id=p_request_id for update;
  if r.id is null then raise exception 'request_not_found'; end if;
  if not exists(select 1 from public.conversations where id=r.conversation_id and type='group') then raise exception 'not_group'; end if;
  if not public.has_conversation_permission(r.conversation_id,'approve_join',auth.uid()) then
    raise exception using errcode='42501',message='approve_join_not_permitted';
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

revoke all on function public.has_group_admin_permission(uuid,text) from public,anon,authenticated;
revoke all on function public.set_group_admin_permissions(uuid,uuid,boolean,boolean,boolean,boolean,boolean) from public,anon,authenticated;

commit;