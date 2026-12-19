create or replace function public.set_group_member_role(p_conversation_id uuid,p_user_id uuid,p_role text)
returns void
language plpgsql
security definer
set search_path='public','private'
as $$
declare v_previous_role text;
begin
  if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  if not exists(select 1 from public.conversations where id=p_conversation_id and type='group') then raise exception 'not_group'; end if;
  if not private.has_conversation_permission(p_conversation_id,'MANAGE_ADMINS'::public.conversation_permission_v2,auth.uid()) then
    raise exception using errcode='42501',message='owner_only';
  end if;
  if p_role not in ('member','moderator','admin') then raise exception 'invalid_role'; end if;
  if exists(select 1 from public.conversations where id=p_conversation_id and created_by=p_user_id) then raise exception 'cannot_change_owner'; end if;
  select role into v_previous_role from public.conversation_members
  where conversation_id=p_conversation_id and user_id=p_user_id for update;
  if not found then raise exception 'member_not_found'; end if;

  update public.conversation_members set role=p_role
  where conversation_id=p_conversation_id and user_id=p_user_id;

  if p_role in ('admin','moderator') then
    insert into public.conversation_admins(conversation_id,user_id,role)
    values(p_conversation_id,p_user_id,p_role)
    on conflict(conversation_id,user_id) do update set role=excluded.role;
  else
    delete from public.conversation_admins
    where conversation_id=p_conversation_id and user_id=p_user_id;
    delete from public.group_admin_permissions
    where conversation_id=p_conversation_id and user_id=p_user_id;
  end if;

  insert into public.group_audit_logs(conversation_id,actor_id,action,target_user_id,details)
  values(p_conversation_id,auth.uid(),
    case
      when p_role='admin' then 'admin_promoted'
      when p_role='moderator' then 'moderator_assigned'
      when v_previous_role='admin' then 'admin_demoted'
      when v_previous_role='moderator' then 'moderator_removed'
      else 'member_role_restored'
    end,
    p_user_id,jsonb_build_object('previous_role',v_previous_role,'new_role',p_role));
  insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id,details)
  values(p_conversation_id,auth.uid(),'role_changed',p_user_id,
    jsonb_build_object('previous_role',v_previous_role,'new_role',p_role));
end;
$$;