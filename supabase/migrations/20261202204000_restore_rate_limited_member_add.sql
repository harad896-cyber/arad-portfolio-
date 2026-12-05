create or replace function public.add_conversation_member(p_conversation_id uuid,p_user_id uuid)
returns jsonb
language plpgsql
security definer
set search_path=''
as $$
declare v_type text; v_rows integer;
begin
  if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  if p_user_id is null or p_user_id=auth.uid() then raise exception 'invalid_target_user'; end if;
  if not private.has_conversation_permission(p_conversation_id,'ADD_MEMBER'::public.conversation_permission_v2,auth.uid()) then
    raise exception using errcode='42501',message='add_member_not_permitted';
  end if;
  select c.type into v_type from public.conversations c where c.id=p_conversation_id for update;
  if v_type not in ('group','channel') then raise exception 'conversation_not_found'; end if;
  if not exists(select 1 from public.profiles p where p.id=p_user_id) then raise exception 'user_not_found'; end if;
  if exists(select 1 from public.group_banned_members b where b.conversation_id=p_conversation_id and b.user_id=p_user_id) then
    raise exception using errcode='42501',message='target_user_banned';
  end if;
  perform private.consume_conversation_rate_limit(p_conversation_id,'add_member',20,3600);
  insert into public.conversation_members(conversation_id,user_id,role)
  values(p_conversation_id,p_user_id,case when v_type='channel' then 'subscriber' else 'member' end)
  on conflict(conversation_id,user_id) do nothing;
  get diagnostics v_rows=row_count;
  if v_rows>0 then
    insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id,details)
    values(p_conversation_id,auth.uid(),'member_added',p_user_id,jsonb_build_object('type',v_type));
    insert into public.group_audit_logs(conversation_id,actor_id,action,target_user_id)
    values(p_conversation_id,auth.uid(),'member_added',p_user_id);
  end if;
  return jsonb_build_object('status',case when v_rows>0 then 'added' else 'already_member' end,'type',v_type);
end;
$$;
revoke all on function public.add_conversation_member(uuid,uuid) from public,anon;
grant execute on function public.add_conversation_member(uuid,uuid) to authenticated;