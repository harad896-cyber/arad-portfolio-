begin;

create or replace function public.create_channel_with_owner_and_username(
  p_title text,
  p_description text default '',
  p_channel_id text default null,
  p_channel_mode text default 'one_way',
  p_external_mapping_enabled boolean default false,
  p_username text default null,
  p_is_public boolean default false,
  p_join_approval boolean default false
) returns uuid
language plpgsql
security definer
set search_path='public','private'
as $$
declare
  v_uid uuid:=auth.uid();
  v_username text:=nullif(lower(trim(coalesce(p_username,''))),'');
  v_conversation_id uuid;
begin
  if v_uid is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  if coalesce(p_is_public,false) and v_username is null then
    raise exception using errcode='22023',message='public_channel_requires_username';
  end if;
  if v_username is not null and v_username !~ '^[a-z0-9_]{3,32}$' then
    raise exception using errcode='22023',message='invalid_channel_username';
  end if;
  if v_username is not null and exists(
    select 1 from public.conversations
    where lower(username)=v_username
  ) then
    raise exception using errcode='23505',message='channel_username_taken';
  end if;

  v_conversation_id:=public.create_channel_with_owner(
    p_title,p_description,p_channel_id,p_channel_mode,p_external_mapping_enabled
  );
  update public.conversations
  set username=v_username,
      is_public=coalesce(p_is_public,false),
      join_approval=coalesce(p_join_approval,false)
  where id=v_conversation_id and type='channel';

  insert into public.group_audit_logs(conversation_id,actor_id,action,details)
  values(v_conversation_id,v_uid,'channel_discovery_settings_created',
    jsonb_build_object('username',v_username,'is_public',coalesce(p_is_public,false),
      'join_approval',coalesce(p_join_approval,false)));

  return v_conversation_id;
end;
$$;

revoke all on function public.create_channel_with_owner_and_username(text,text,text,text,boolean,text,boolean,boolean) from public,anon;
grant execute on function public.create_channel_with_owner_and_username(text,text,text,text,boolean,text,boolean,boolean) to authenticated;

commit;
