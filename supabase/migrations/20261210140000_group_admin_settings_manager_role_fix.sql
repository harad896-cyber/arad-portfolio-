begin;

-- Group-wide settings are controlled by the conversation manager role:
-- owner and admin. Per-admin permission overrides remain for moderation actions,
-- but must not silently disable the manager's ability to configure the group.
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
returns void language plpgsql security definer
set search_path to 'public','private'
as $function$
declare
  uid uuid := auth.uid();
  v_role text;
  current_row public.conversations%rowtype;
  clean_username text := nullif(lower(trim(coalesce(p_username,''))),'');
  v_auto_delete_seconds integer;
begin
  if uid is null then raise exception using errcode='42501', message='not_authenticated'; end if;
  select * into current_row from public.conversations
    where id=p_conversation_id and type='group' for update;
  if not found then raise exception 'not_group'; end if;
  v_role := public.conversation_actor_role(p_conversation_id,uid);
  if v_role not in ('owner','admin') then
    raise exception using errcode='42501', message='group_settings_manager_only';
  end if;
  if p_auto_delete_seconds is not null and p_auto_delete_seconds not in (0,86400,604800,2592000) then
    raise exception 'invalid_auto_delete_seconds';
  end if;
  if coalesce(p_is_public,current_row.is_public) and clean_username is null
     and coalesce(current_row.username,'')='' then
    raise exception 'public_conversation_requires_username';
  end if;
  if clean_username is not null and clean_username !~ '^[a-z0-9_]{3,32}$' then
    raise exception 'invalid_conversation_username';
  end if;
  if clean_username is not null and exists(
    select 1 from public.conversations where lower(username)=clean_username and id<>p_conversation_id
  ) then raise exception 'username_taken'; end if;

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
    select auto_delete_seconds into v_auto_delete_seconds from public.conversations where id=p_conversation_id;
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

create or replace function public.set_group_posting_rules(
  p_conversation_id uuid,p_allow_member_text boolean,p_allow_member_media boolean,p_allow_member_stickers_gifs boolean
)
returns void language plpgsql security definer
set search_path to 'public','private'
as $function$
declare
  v_role text;
  v_text boolean:=coalesce(p_allow_member_text,true);
  v_media boolean:=coalesce(p_allow_member_media,true);
  v_stickers boolean:=coalesce(p_allow_member_stickers_gifs,true);
begin
  if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  if not exists(select 1 from public.conversations where id=p_conversation_id and type='group') then
    raise exception using errcode='22023',message='group_not_found';
  end if;
  v_role:=public.conversation_actor_role(p_conversation_id,auth.uid());
  if v_role not in ('owner','admin') then
    raise exception using errcode='42501',message='group_settings_not_permitted';
  end if;

  update public.conversations set
    group_allow_member_text=v_text,group_allow_member_media=v_media,
    group_allow_member_stickers_gifs=v_stickers,
    only_admins_can_post=not (v_text or v_media or v_stickers)
  where id=p_conversation_id and type='group';

  insert into public.group_settings(chat_id,permission_code,enabled,set_by,updated_at)
  values
    (p_conversation_id,'send_messages',v_text,auth.uid(),now()),
    (p_conversation_id,'send_media',v_media,auth.uid(),now()),
    (p_conversation_id,'send_stickers',v_stickers,auth.uid(),now())
  on conflict(chat_id,permission_code) do update
    set enabled=excluded.enabled,set_by=auth.uid(),updated_at=now();

  update public.conversation_settings set
    who_can_send_messages=case when v_text then 'all_members'::public.conversation_actor_scope
      else 'admins_only'::public.conversation_actor_scope end,
    updated_by=auth.uid(),updated_at=now()
  where conversation_id=p_conversation_id;

  insert into public.group_audit_logs(conversation_id,actor_id,action,details)
  values(p_conversation_id,auth.uid(),'group_posting_rules_changed',
    jsonb_build_object('allow_member_text',v_text,'allow_member_media',v_media,
      'allow_member_stickers_gifs',v_stickers,'actor_role',v_role));
  insert into public.conversation_security_audit(conversation_id,actor_id,action,details)
  values(p_conversation_id,auth.uid(),'group_posting_rules_changed',
    jsonb_build_object('allow_member_text',v_text,'allow_member_media',v_media,
      'allow_member_stickers_gifs',v_stickers,'actor_role',v_role));
end;
$function$;

commit;