begin;

create or replace function public.get_group_admin_permissions(
  p_conversation_id uuid,p_user_id uuid
) returns table(permission_key text,enabled boolean)
language plpgsql stable security definer set search_path='public','private'
as $$
declare v_role text; v_perm public.conversation_permission_v2;
begin
  if public.conversation_actor_role(p_conversation_id,auth.uid())<>'owner' then
    raise exception using errcode='42501',message='owner_only';
  end if;
  if not exists(select 1 from public.conversations where id=p_conversation_id and type='group') then
    raise exception using errcode='22023',message='group_not_found';
  end if;
  v_role:=public.conversation_actor_role(p_conversation_id,p_user_id);
  if v_role<>'admin' then raise exception using errcode='22023',message='target_is_not_group_admin'; end if;
  foreach v_perm in array enum_range(null::public.conversation_permission_v2) loop
    if v_perm='MANAGE_ADMINS' then
      return query select v_perm::text,false;
    else
      return query select v_perm::text,
        coalesce(private.has_conversation_permission(p_conversation_id,v_perm,p_user_id),false);
    end if;
  end loop;
end $$;

create or replace function public.set_group_admin_permission(
  p_conversation_id uuid,p_user_id uuid,p_permission text,p_allowed boolean
) returns void language plpgsql security definer set search_path='public','private'
as $$
declare v_perm public.conversation_permission_v2;
begin
  if public.conversation_actor_role(p_conversation_id,auth.uid())<>'owner' then
    raise exception using errcode='42501',message='owner_only';
  end if;
  if not exists(select 1 from public.conversations where id=p_conversation_id and type='group') then
    raise exception using errcode='22023',message='group_not_found';
  end if;
  if public.conversation_actor_role(p_conversation_id,p_user_id)<>'admin' then
    raise exception using errcode='22023',message='target_is_not_group_admin';
  end if;
  if p_permission not in ('SEND_MESSAGE','SEND_MEDIA','ADD_MEMBER','CREATE_INVITE_LINK',
    'REVOKE_INVITE_LINK','PIN_MESSAGE','DELETE_ANY_MESSAGE','EDIT_GROUP_INFO',
    'MUTE_MEMBER','BAN_MEMBER','VIEW_MEMBERS','REACT') then
    raise exception using errcode='22023',message='invalid_admin_permission';
  end if;
  v_perm:=p_permission::public.conversation_permission_v2;
  insert into public.conversation_permission_overrides(
    conversation_id,user_id,permission,allowed,updated_by,updated_at
  ) values(p_conversation_id,p_user_id,v_perm,p_allowed,auth.uid(),now())
  on conflict(conversation_id,user_id,permission) do update
    set allowed=excluded.allowed,updated_by=auth.uid(),updated_at=now();
  insert into public.group_audit_logs(conversation_id,actor_id,action,target_user_id,details)
  values(p_conversation_id,auth.uid(),'admin_permission_changed',p_user_id,
    jsonb_build_object('permission',p_permission,'allowed',p_allowed));
  insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id,details)
  values(p_conversation_id,auth.uid(),'admin_permission_changed',p_user_id,
    jsonb_build_object('permission',p_permission,'allowed',p_allowed));
end $$;

revoke all on function public.get_group_admin_permissions(uuid,uuid) from public,anon;
grant execute on function public.get_group_admin_permissions(uuid,uuid) to authenticated;
revoke all on function public.set_group_admin_permission(uuid,uuid,text,boolean) from public,anon;
grant execute on function public.set_group_admin_permission(uuid,uuid,text,boolean) to authenticated;

commit;
