begin;

alter table public.conversation_members
  add column if not exists added_by uuid references auth.users(id) on delete set null;

create index if not exists conversation_members_added_by_idx
  on public.conversation_members(conversation_id,added_by)
  where added_by is not null;

create or replace function private.set_conversation_member_added_by()
returns trigger language plpgsql security definer set search_path=''
as $$
begin
  if current_setting('request.jwt.claim.role',true)='service_role' then
    if new.added_by is null then new.added_by:=new.user_id; end if;
  else
    new.added_by:=auth.uid();
  end if;
  return new;
end $$;

drop trigger if exists a_set_conversation_member_added_by on public.conversation_members;
create trigger a_set_conversation_member_added_by
before insert on public.conversation_members
for each row execute function private.set_conversation_member_added_by();
revoke all on function private.set_conversation_member_added_by() from public,anon,authenticated;

create or replace function public.remove_group_member(p_conversation_id uuid,p_user_id uuid)
returns boolean language plpgsql security definer set search_path='public','private'
as $$
declare
  v_actor_role text;
  v_target_role text;
  v_added_by uuid;
  v_can_remove boolean;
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
  v_can_remove:=private.has_conversation_permission(
    p_conversation_id,'BAN_MEMBER'::public.conversation_permission_v2,auth.uid()
  );
  if not v_can_remove and v_added_by is distinct from auth.uid() then
    raise exception using errcode='42501',message='remove_only_members_you_added';
  end if;
  delete from public.conversation_members where conversation_id=p_conversation_id and user_id=p_user_id;
  if found then
    delete from public.conversation_admins where conversation_id=p_conversation_id and user_id=p_user_id;
    insert into public.group_audit_logs(conversation_id,actor_id,action,target_user_id,details)
      values(p_conversation_id,auth.uid(),'member_removed',p_user_id,
        jsonb_build_object('removal_scope',case when v_can_remove then 'moderation' else 'added_by_actor' end));
    insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id,details)
      values(p_conversation_id,auth.uid(),'group_member_removed',p_user_id,
        jsonb_build_object('removal_scope',case when v_can_remove then 'moderation' else 'added_by_actor' end));
  end if;
  return found;
end $$;

revoke all on function public.remove_group_member(uuid,uuid) from public,anon;
grant execute on function public.remove_group_member(uuid,uuid) to authenticated;

commit;
