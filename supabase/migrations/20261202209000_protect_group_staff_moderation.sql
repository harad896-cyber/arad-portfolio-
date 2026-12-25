begin;

create or replace function public.remove_group_member(p_conversation_id uuid,p_user_id uuid)
returns boolean
language plpgsql
security definer
set search_path='public','private'
as $$
declare v_actor_role text; v_target_role text;
begin
  if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  if not exists(select 1 from public.conversations where id=p_conversation_id and type='group') then raise exception 'not_group'; end if;
  if not private.has_conversation_permission(p_conversation_id,'BAN_MEMBER'::public.conversation_permission_v2,auth.uid()) then
    raise exception using errcode='42501',message='remove_member_not_permitted';
  end if;
  v_actor_role:=public.conversation_actor_role(p_conversation_id,auth.uid());
  v_target_role:=public.conversation_actor_role(p_conversation_id,p_user_id);
  if v_target_role is null then raise exception 'member_not_found'; end if;
  if p_user_id=auth.uid() then raise exception 'cannot_remove_self_use_leave'; end if;
  if v_target_role='owner' then raise exception 'cannot_remove_owner'; end if;
  if v_target_role in ('admin','moderator') and v_actor_role<>'owner' then
    raise exception using errcode='42501',message='only_owner_can_remove_group_staff';
  end if;
  delete from public.conversation_members where conversation_id=p_conversation_id and user_id=p_user_id;
  if found then
    delete from public.conversation_admins where conversation_id=p_conversation_id and user_id=p_user_id;
    insert into public.group_audit_logs(conversation_id,actor_id,action,target_user_id)
    values(p_conversation_id,auth.uid(),'member_removed',p_user_id);
    insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id)
    values(p_conversation_id,auth.uid(),'group_member_removed',p_user_id);
  end if;
  return found;
end;
$$;

create or replace function public.ban_group_member(p_conversation_id uuid,p_user_id uuid,p_reason text default null)
returns void
language plpgsql
security definer
set search_path='public','private'
as $$
declare v_actor_role text; v_target_role text;
begin
  if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  if not exists(select 1 from public.conversations where id=p_conversation_id and type='group') then raise exception 'not_group'; end if;
  if not private.has_conversation_permission(p_conversation_id,'BAN_MEMBER'::public.conversation_permission_v2,auth.uid()) then
    raise exception using errcode='42501',message='ban_member_not_permitted';
  end if;
  v_actor_role:=public.conversation_actor_role(p_conversation_id,auth.uid());
  v_target_role:=public.conversation_actor_role(p_conversation_id,p_user_id);
  if v_target_role is null then raise exception 'member_not_found'; end if;
  if p_user_id=auth.uid() then raise exception 'cannot_ban_self'; end if;
  if v_target_role='owner' then raise exception 'cannot_ban_owner'; end if;
  if v_target_role in ('admin','moderator') and v_actor_role<>'owner' then
    raise exception using errcode='42501',message='only_owner_can_ban_group_staff';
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

commit;