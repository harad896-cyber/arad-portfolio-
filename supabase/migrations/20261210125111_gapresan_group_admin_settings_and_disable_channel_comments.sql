begin;

-- Group settings are manager-only. Admins may edit the same group settings as the owner,
-- while all authorization still passes through the server permission resolver.
create or replace function public.update_group_settings(
  p_conversation_id uuid,
  p_title text,
  p_description text,
  p_avatar_url text,
  p_is_public boolean,
  p_username text,
  p_join_approval boolean,
  p_only_admins_can_post boolean,
  p_only_admins_can_add boolean,
  p_auto_delete_seconds integer,
  p_allow_reactions boolean
)
returns void
language plpgsql
security definer
set search_path to 'public','private'
as $function$
declare
  uid uuid := auth.uid();
  v_role text;
  current_row public.conversations%rowtype;
  clean_username text := nullif(lower(trim(coalesce(p_username,''))),'');
  v_auto_delete_seconds integer;
begin
  if uid is null then
    raise exception using errcode='42501', message='not_authenticated';
  end if;

  select * into current_row
  from public.conversations
  where id=p_conversation_id and type='group'
  for update;
  if not found then raise exception 'not_group'; end if;

  v_role := public.conversation_actor_role(p_conversation_id,uid);
  if v_role not in ('owner','admin') then
    raise exception using errcode='42501', message='group_settings_manager_only';
  end if;

  if not private.has_conversation_permission(
    p_conversation_id,'EDIT_GROUP_INFO'::public.conversation_permission_v2,uid
  ) then
    raise exception using errcode='42501', message='edit_group_not_permitted';
  end if;

  if p_auto_delete_seconds is not null
     and p_auto_delete_seconds not in (0,86400,604800,2592000) then
    raise exception 'invalid_auto_delete_seconds';
  end if;
  if coalesce(p_is_public,current_row.is_public)
     and clean_username is null
     and coalesce(current_row.username,'')='' then
    raise exception 'public_conversation_requires_username';
  end if;
  if clean_username is not null and clean_username !~ '^[a-z0-9_]{3,32}$' then
    raise exception 'invalid_conversation_username';
  end if;
  if clean_username is not null and exists(
    select 1 from public.conversations
    where lower(username)=clean_username and id<>p_conversation_id
  ) then
    raise exception 'username_taken';
  end if;

  update public.conversations set
    title=coalesce(nullif(trim(p_title),''),title),
    description=coalesce(p_description,description),
    avatar_url=coalesce(p_avatar_url,avatar_url),
    is_public=coalesce(p_is_public,is_public),
    username=case when p_username is not null then clean_username else username end,
    join_approval=coalesce(p_join_approval,join_approval),
    only_admins_can_post=coalesce(p_only_admins_can_post,only_admins_can_post),
    only_admins_can_add=coalesce(p_only_admins_can_add,only_admins_can_add),
    auto_delete_seconds=coalesce(p_auto_delete_seconds,auto_delete_seconds),
    allow_reactions=coalesce(p_allow_reactions,allow_reactions)
  where id=p_conversation_id;

  if p_auto_delete_seconds is not null then
    select auto_delete_seconds into v_auto_delete_seconds
    from public.conversations where id=p_conversation_id;
    if coalesce(v_auto_delete_seconds,0)=0 then
      delete from public.message_ttl where conversation_id=p_conversation_id;
    else
      insert into public.message_ttl(conversation_id,ttl_seconds,enabled_by,updated_at)
      values(p_conversation_id,v_auto_delete_seconds,uid,now())
      on conflict(conversation_id) do update
        set ttl_seconds=excluded.ttl_seconds,enabled_by=excluded.enabled_by,updated_at=now();
    end if;
  end if;

  insert into public.group_audit_logs(conversation_id,actor_id,action,details)
  values(p_conversation_id,uid,'settings_updated',
    jsonb_build_object('type','group','title',p_title,'is_public',p_is_public,
      'username',clean_username,'auto_delete_seconds',p_auto_delete_seconds,
      'allow_reactions',p_allow_reactions,'actor_role',v_role));
  insert into public.conversation_security_audit(conversation_id,actor_id,action,details)
  values(p_conversation_id,uid,'group_settings_updated',
    jsonb_build_object('title',p_title,'is_public',p_is_public,
      'username',clean_username,'actor_role',v_role));
end;
$function$;

-- Disable channel comments for existing channels. Existing comment history is
-- retained; no new comments or edits pass the permission resolver.
update public.conversation_settings s
set comments_enabled=false,
    who_can_comment='owner_only'::public.conversation_actor_scope,
    updated_at=now()
from public.conversations c
where c.id=s.conversation_id and c.type='channel'
  and (s.comments_enabled is distinct from false
       or s.who_can_comment is distinct from 'owner_only'::public.conversation_actor_scope);

-- Future settings saves cannot turn comments back on.
create or replace function public.update_conversation_shared_settings(
  p_conversation_id uuid,
  p_allow_reactions boolean,
  p_who_can_react public.conversation_actor_scope,
  p_comments_enabled boolean,
  p_who_can_comment public.conversation_actor_scope
)
returns void
language plpgsql
security definer
set search_path to 'public','private'
as $function$
declare
  v_type text;
  v_role text;
begin
  if auth.uid() is null then
    raise exception using errcode='42501', message='not_authenticated';
  end if;

  v_role := public.conversation_actor_role(p_conversation_id,auth.uid());
  if v_role not in ('owner','admin') then
    raise exception using errcode='42501', message='settings_admin_only';
  end if;

  select type into v_type from public.conversations where id=p_conversation_id;
  if v_type not in ('group','channel') then
    raise exception 'conversation_not_found';
  end if;
  if v_type='group' and p_comments_enabled then
    raise exception using errcode='22023', message='comments_are_channel_only';
  end if;

  update public.conversation_settings
  set allow_reactions=coalesce(p_allow_reactions,false),
      who_can_react=p_who_can_react,
      comments_enabled=false,
      who_can_comment='owner_only'::public.conversation_actor_scope,
      updated_by=auth.uid(),
      updated_at=now()
  where conversation_id=p_conversation_id;
  if not found then raise exception 'conversation_settings_missing'; end if;

  update public.conversations
  set allow_reactions=coalesce(p_allow_reactions,false)
  where id=p_conversation_id;

  insert into public.group_audit_logs(conversation_id,actor_id,action,details)
  values(p_conversation_id,auth.uid(),'shared_settings_updated',
    jsonb_build_object('type',v_type,'allow_reactions',p_allow_reactions,
      'who_can_react',p_who_can_react,'comments_enabled',false,
      'who_can_comment','owner_only'));
  insert into public.conversation_security_audit(conversation_id,actor_id,action,details)
  values(p_conversation_id,auth.uid(),'shared_settings_updated',
    jsonb_build_object('type',v_type,'allow_reactions',p_allow_reactions,
      'who_can_react',p_who_can_react,'comments_enabled',false,
      'who_can_comment','owner_only'));
end;
$function$;

commit;
