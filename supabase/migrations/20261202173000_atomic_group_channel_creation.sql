begin;

create or replace function public.create_group_with_members(p_title text,p_user_ids uuid[] default '{}'::uuid[])
returns uuid
language plpgsql
security definer
set search_path='public','private'
as $$
declare
  v_uid uuid:=auth.uid();
  v_title text:=btrim(coalesce(p_title,''));
  v_ids uuid[];
  v_conversation_id uuid;
begin
  if v_uid is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  if char_length(v_title)<1 or char_length(v_title)>80 then raise exception 'invalid_group_title'; end if;
  select coalesce(array_agg(distinct x),array[]::uuid[]) into v_ids
  from unnest(coalesce(p_user_ids,array[]::uuid[])) as u(x)
  where x is not null and x<>v_uid;
  if cardinality(v_ids)>50 then raise exception 'too_many_initial_group_members'; end if;
  if exists(select 1 from unnest(v_ids) as u(x) where not exists(select 1 from auth.users au where au.id=x)) then
    raise exception 'target_user_not_found';
  end if;

  insert into public.conversations(type,title,created_by)
  values('group',v_title,v_uid)
  returning id into v_conversation_id;

  -- Conversation triggers create settings and the creator's owner membership.
  insert into public.conversation_admins(conversation_id,user_id,role)
  values(v_conversation_id,v_uid,'owner')
  on conflict(conversation_id,user_id) do update set role='owner';

  insert into public.conversation_members(conversation_id,user_id,role)
  select v_conversation_id,x,'member' from unnest(v_ids) as u(x)
  on conflict(conversation_id,user_id) do nothing;

  insert into public.group_audit_logs(conversation_id,actor_id,action,details)
  values(v_conversation_id,v_uid,'group_created',jsonb_build_object('initial_members',cardinality(v_ids)));
  insert into public.conversation_security_audit(conversation_id,actor_id,action,details)
  values(v_conversation_id,v_uid,'group_created',jsonb_build_object('initial_members',cardinality(v_ids)));

  return v_conversation_id;
end;
$$;

create or replace function public.create_channel_with_owner(p_title text,p_description text default '')
returns uuid
language plpgsql
security definer
set search_path='public','private'
as $$
declare
  v_uid uuid:=auth.uid();
  v_title text:=btrim(coalesce(p_title,''));
  v_description text:=btrim(coalesce(p_description,''));
  v_conversation_id uuid;
begin
  if v_uid is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  if char_length(v_title)<1 or char_length(v_title)>80 then raise exception 'invalid_channel_title'; end if;
  if char_length(v_description)>2000 then raise exception 'channel_description_too_long'; end if;

  insert into public.conversations(type,title,description,created_by)
  values('channel',v_title,v_description,v_uid)
  returning id into v_conversation_id;

  insert into public.conversation_members(conversation_id,user_id,role)
  values(v_conversation_id,v_uid,'subscriber')
  on conflict(conversation_id,user_id) do nothing;
  insert into public.conversation_admins(conversation_id,user_id,role)
  values(v_conversation_id,v_uid,'owner')
  on conflict(conversation_id,user_id) do update set role='owner';

  insert into public.group_audit_logs(conversation_id,actor_id,action,details)
  values(v_conversation_id,v_uid,'channel_created',jsonb_build_object('description_length',char_length(v_description)));
  insert into public.conversation_security_audit(conversation_id,actor_id,action,details)
  values(v_conversation_id,v_uid,'channel_created',jsonb_build_object('description_length',char_length(v_description)));

  return v_conversation_id;
end;
$$;

revoke all on function public.create_group_with_members(text,uuid[]) from public,anon;
grant execute on function public.create_group_with_members(text,uuid[]) to authenticated;
revoke all on function public.create_channel_with_owner(text,text) from public,anon;
grant execute on function public.create_channel_with_owner(text,text) to authenticated;

commit;