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
  if exists(select 1 from public.conversation_members where conversation_id=cid and user_id=auth.uid()) then return cid; end if;
  if exists(select 1 from public.group_banned_members where conversation_id=cid and user_id=auth.uid()) then
    raise exception using errcode='42501',message='banned';
  end if;

  if needs_approval then
    insert into public.conversation_join_requests(conversation_id,user_id,status)
    values(cid,auth.uid(),'pending')
    on conflict(conversation_id,user_id) do update
      set status='pending',invite_link_id=null,created_at=now(),reviewed_by=null,reviewed_at=null;
    get diagnostics affected=row_count;
    if affected>0 then
      if ctype='group' then
        insert into public.group_audit_logs(conversation_id,actor_id,action,target_user_id,details)
        values(cid,auth.uid(),'join_requested_by_public_username',auth.uid(),
          jsonb_build_object('source','public_username','username',clean_username));
      end if;
      insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id,details)
      values(cid,auth.uid(),case when ctype='channel' then 'channel_join_requested_by_username' else 'group_join_requested_by_username' end,
        auth.uid(),jsonb_build_object('source','public_username','username',clean_username,'type',ctype));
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