create or replace function public.join_conversation_with_invite(p_token text)
returns jsonb
language plpgsql
security definer
set search_path='public','private','extensions'
as $$
declare
  v_link public.conversation_invite_links%rowtype;
  v_type text;
  v_join_approval boolean;
  v_uid uuid:=auth.uid();
  v_rows integer;
begin
  if v_uid is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  if p_token is null or length(p_token)<>64 or p_token !~ '^[a-f0-9]{64}$' then raise exception 'invite_invalid'; end if;
  select * into v_link
  from public.conversation_invite_links
  where token_hash=encode(extensions.digest(p_token,'sha256'),'hex')
  for update;
  if not found or v_link.revoked_at is not null then raise exception 'invite_invalid'; end if;
  if v_link.expires_at is not null and v_link.expires_at<=now() then raise exception 'invite_expired'; end if;
  if v_link.max_uses is not null and v_link.use_count>=v_link.max_uses then raise exception 'invite_limit_reached'; end if;
  perform private.consume_conversation_rate_limit(v_link.conversation_id,'join_invite',10,60);
  if exists(select 1 from public.group_banned_members where conversation_id=v_link.conversation_id and user_id=v_uid) then
    raise exception using errcode='42501',message='user_banned';
  end if;
  if exists(select 1 from public.conversation_members where conversation_id=v_link.conversation_id and user_id=v_uid) then
    return jsonb_build_object('status','already_member','conversation_id',v_link.conversation_id);
  end if;
  select type,join_approval into v_type,v_join_approval
  from public.conversations where id=v_link.conversation_id;
  if v_type not in ('group','channel') then raise exception 'conversation_not_found'; end if;

  -- Approval is controlled by the explicit link/conversation setting, not by
  -- whether the conversation is public or private. A private invite is itself
  -- the authorization to join when approval is disabled.
  if v_link.requires_approval or coalesce(v_join_approval,false) then
    insert into public.conversation_join_requests(conversation_id,user_id,invite_link_id,status)
    values(v_link.conversation_id,v_uid,v_link.id,'pending')
    on conflict(conversation_id,user_id) do update
      set invite_link_id=excluded.invite_link_id,status='pending',created_at=now(),
          reviewed_by=null,reviewed_at=null;
    update public.conversation_invite_links set use_count=use_count+1 where id=v_link.id;
    insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id,invite_link_id)
    values(v_link.conversation_id,v_uid,'join_requested_by_invite',v_uid,v_link.id);
    return jsonb_build_object('status','pending_approval','conversation_id',v_link.conversation_id);
  end if;

  insert into public.conversation_members(conversation_id,user_id,role)
  values(v_link.conversation_id,v_uid,case when v_type='channel' then 'subscriber' else 'member' end)
  on conflict(conversation_id,user_id) do nothing;
  get diagnostics v_rows=row_count;
  if v_rows>0 then
    update public.conversation_invite_links set use_count=use_count+1 where id=v_link.id;
    insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id,invite_link_id)
    values(v_link.conversation_id,v_uid,'member_joined_by_invite',v_uid,v_link.id);
    insert into public.group_audit_logs(conversation_id,actor_id,action,target_user_id)
    values(v_link.conversation_id,v_uid,'joined_by_link',v_uid);
  end if;
  return jsonb_build_object('status','joined','conversation_id',v_link.conversation_id);
end;
$$;