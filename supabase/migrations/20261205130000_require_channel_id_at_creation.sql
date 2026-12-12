begin;

drop function if exists public.create_channel_with_owner(text,text);
create function public.create_channel_with_owner(
  p_title text,
  p_description text default '',
  p_channel_id text default null,
  p_channel_mode text default 'one_way',
  p_external_mapping_enabled boolean default false
) returns uuid
language plpgsql security definer set search_path='public','private'
as $$
declare
  v_uid uuid:=auth.uid();
  v_title text:=btrim(coalesce(p_title,''));
  v_description text:=btrim(coalesce(p_description,''));
  v_channel_id text:=lower(trim(coalesce(p_channel_id,'')));
  v_conversation_id uuid;
begin
  if v_uid is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  if char_length(v_title)<1 or char_length(v_title)>80 then raise exception 'invalid_channel_title'; end if;
  if char_length(v_description)>2000 then raise exception 'channel_description_too_long'; end if;
  if v_channel_id !~ '^[a-z0-9._]{6,64}$' then
    raise exception using errcode='22023',message='invalid_channel_id';
  end if;
  if p_channel_mode not in ('one_way','two_way') then
    raise exception using errcode='22023',message='invalid_channel_mode';
  end if;
  if exists(select 1 from public.conversations where type='channel' and channel_id=v_channel_id) then
    raise exception using errcode='23505',message='channel_id_taken';
  end if;

  insert into public.conversations(
    type,title,description,created_by,channel_id,channel_mode,
    external_mapping_enabled,only_admins_can_post,only_admins_can_add
  ) values(
    'channel',v_title,v_description,v_uid,v_channel_id,p_channel_mode,
    coalesce(p_external_mapping_enabled,false),p_channel_mode='one_way',true
  ) returning id into v_conversation_id;

  insert into public.conversation_members(conversation_id,user_id,role)
    values(v_conversation_id,v_uid,'subscriber')
    on conflict(conversation_id,user_id) do nothing;
  insert into public.conversation_admins(conversation_id,user_id,role)
    values(v_conversation_id,v_uid,'owner')
    on conflict(conversation_id,user_id) do update set role='owner';

  insert into public.group_audit_logs(conversation_id,actor_id,action,details)
    values(v_conversation_id,v_uid,'channel_created',
      jsonb_build_object('channel_id',v_channel_id,'channel_mode',p_channel_mode,
        'external_mapping_enabled',coalesce(p_external_mapping_enabled,false)));
  insert into public.conversation_security_audit(conversation_id,actor_id,action,details)
    values(v_conversation_id,v_uid,'channel_created',
      jsonb_build_object('channel_id',v_channel_id,'channel_mode',p_channel_mode,
        'external_mapping_enabled',coalesce(p_external_mapping_enabled,false)));
  return v_conversation_id;
end;
$$;

revoke all on function public.create_channel_with_owner(text,text,text,text,boolean) from public,anon;
grant execute on function public.create_channel_with_owner(text,text,text,text,boolean) to authenticated;

commit;
