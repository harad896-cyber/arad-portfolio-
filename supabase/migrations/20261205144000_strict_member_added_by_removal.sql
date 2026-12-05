begin;

create or replace function public.remove_group_member(p_conversation_id uuid,p_user_id uuid)
returns boolean language plpgsql security definer set search_path='public','private'
as $$
declare
  v_actor_role text;
  v_target_role text;
  v_added_by uuid;
  v_can_moderate boolean;
begin
  if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  if not exists(select 1 from public.conversations where id=p_conversation_id and type='group') then
    raise exception using errcode='22023',message='not_group';
  end if;
  v_actor_role:=public.conversation_actor_role(p_conversation_id,auth.uid());
  v_target_role:=public.conversation_actor_role(p_conversation_id,p_user_id);
  if v_target_role is null then raise exception 'member_not_found'; end if;
  if p_user_id=auth.uid() then raise exception 'cannot_remove_self_use_leave'; end if;
  if v_target_role='owner' then raise exception 'cannot_remove_owner'; end if;
  if v_target_role in ('admin','moderator') and v_actor_role<>'owner' then
    raise exception using errcode='42501',message='only_owner_can_remove_group_staff';
  end if;
  select added_by into v_added_by from public.conversation_members
    where conversation_id=p_conversation_id and user_id=p_user_id;
  v_can_moderate:=v_actor_role in ('owner','admin','moderator')
    and private.has_conversation_permission(
      p_conversation_id,'BAN_MEMBER'::public.conversation_permission_v2,auth.uid()
    );
  if v_actor_role='member' then
    if v_added_by is distinct from auth.uid() then
      raise exception using errcode='42501',message='remove_only_members_you_added';
    end if;
  elsif not v_can_moderate then
    raise exception using errcode='42501',message='remove_member_not_permitted';
  end if;
  delete from public.conversation_members where conversation_id=p_conversation_id and user_id=p_user_id;
  if found then
    delete from public.conversation_admins where conversation_id=p_conversation_id and user_id=p_user_id;
    insert into public.group_audit_logs(conversation_id,actor_id,action,target_user_id,details)
      values(p_conversation_id,auth.uid(),'member_removed',p_user_id,
        jsonb_build_object('removal_scope',case when v_actor_role='member' then 'added_by_actor' else 'moderation' end));
    insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id,details)
      values(p_conversation_id,auth.uid(),'group_member_removed',p_user_id,
        jsonb_build_object('removal_scope',case when v_actor_role='member' then 'added_by_actor' else 'moderation' end));
  end if;
  return found;
end $$;

revoke all on function public.remove_group_member(uuid,uuid) from public,anon;
grant execute on function public.remove_group_member(uuid,uuid) to authenticated;

commit;
