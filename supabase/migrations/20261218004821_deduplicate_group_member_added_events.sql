-- Avoid duplicate member-added audit rows. The AFTER INSERT trigger on
-- conversation_members writes the group_audit_logs event exactly once.
create or replace function public.add_group_members(p_conversation_id uuid,p_user_ids uuid[])
returns integer language plpgsql security definer set search_path='public','private'
as $function$
declare v_added integer := 0; v_target uuid;
begin
 if not private.has_conversation_permission(p_conversation_id,'ADD_MEMBER'::public.conversation_permission_v2,auth.uid()) then
   raise exception using errcode='42501',message='add_members_not_permitted';
 end if;
 if not exists(select 1 from public.conversations where id=p_conversation_id and type='group') then
   raise exception 'not_group';
 end if;
 if coalesce(array_length(p_user_ids,1),0)>20 then raise exception 'too_many_members_per_request'; end if;
 perform private.consume_conversation_rate_limit(p_conversation_id,'add_member',20,3600);
 foreach v_target in array coalesce(p_user_ids,'{}'::uuid[]) loop
   if v_target is null or v_target=auth.uid()
      or exists(select 1 from public.group_banned_members where conversation_id=p_conversation_id and user_id=v_target) then
     continue;
   end if;
   insert into public.conversation_members(conversation_id,user_id,role)
     values(p_conversation_id,v_target,'member') on conflict do nothing;
   if found then
     v_added := v_added+1;
     insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id)
       values(p_conversation_id,auth.uid(),'group_member_added',v_target);
   end if;
 end loop;
 return v_added;
end;
$function$;
