begin;

create or replace function private.enforce_group_settings_manager()
returns trigger language plpgsql security definer set search_path=''
as $function$
declare v_role text; v_changed boolean;
begin
  if old.type <> 'group' then return new; end if;
  v_changed :=
    new.is_public is distinct from old.is_public
    or new.username is distinct from old.username
    or new.join_approval is distinct from old.join_approval
    or new.title is distinct from old.title
    or new.description is distinct from old.description
    or new.avatar_url is distinct from old.avatar_url
    or new.only_admins_can_post is distinct from old.only_admins_can_post
    or new.only_admins_can_add is distinct from old.only_admins_can_add
    or new.auto_delete_seconds is distinct from old.auto_delete_seconds
    or new.allow_reactions is distinct from old.allow_reactions
    or new.group_protect_content is distinct from old.group_protect_content
    or new.group_hide_members is distinct from old.group_hide_members;
  if not v_changed then return new; end if;
  v_role:=public.conversation_actor_role(old.id,auth.uid());
  if v_role not in ('owner','admin') then
    raise exception using errcode='42501',message='group_settings_owner_admin_only';
  end if;
  return new;
end;
$function$;

create or replace function public.update_group_display_settings(
  p_conversation_id uuid,p_protect_content boolean,p_hide_members boolean
) returns void language plpgsql security definer
set search_path='public','private'
as $function$
declare v_role text;
begin
  if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  if not exists(select 1 from public.conversations where id=p_conversation_id and type='group') then
    raise exception using errcode='22023',message='group_not_found';
  end if;
  v_role:=public.conversation_actor_role(p_conversation_id,auth.uid());
  if v_role not in ('owner','admin') then
    raise exception using errcode='42501',message='group_settings_owner_admin_only';
  end if;
  update public.conversations
  set group_protect_content=coalesce(p_protect_content,false),
      group_hide_members=coalesce(p_hide_members,false)
  where id=p_conversation_id and type='group';
  insert into public.group_audit_logs(conversation_id,actor_id,action,details)
  values(p_conversation_id,auth.uid(),'group_display_settings_updated',
    jsonb_build_object('group_protect_content',coalesce(p_protect_content,false),
      'group_hide_members',coalesce(p_hide_members,false)));
end;
$function$;

create or replace function public.update_group_settings(
  p_conversation_id uuid,p_title text,p_description text,p_avatar_url text,
  p_is_public boolean,p_username text,p_join_approval boolean,
  p_only_admins_can_post boolean,p_only_admins_can_add boolean,
  p_auto_delete_seconds integer,p_allow_reactions boolean
) returns void language plpgsql security definer
set search_path='public','private'
as $function$
declare
  uid uuid:=auth.uid();
  current_row public.conversations%rowtype;
  clean_username text:=nullif(lower(trim(coalesce(p_username,''))),'');
  effective_username text;
  v_role text;
  v_visibility_changed boolean;
  v_info_changed boolean;
  v_rules_changed boolean;
  v_auto_delete_seconds integer;
begin
  if uid is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  select * into current_row from public.conversations
    where id=p_conversation_id and type='group' for update;
  if not found then raise exception 'not_group'; end if;
  v_role:=public.conversation_actor_role(p_conversation_id,uid);
  if v_role not in ('owner','admin') then
    raise exception using errcode='42501',message='group_settings_owner_admin_only';
  end if;

  v_visibility_changed :=
    (p_is_public is not null and p_is_public is distinct from current_row.is_public)
    or (p_username is not null and clean_username is distinct from current_row.username)
    or (p_join_approval is not null and p_join_approval is distinct from current_row.join_approval);
  v_info_changed :=
    (p_title is not null and coalesce(nullif(trim(p_title),''),current_row.title) is distinct from current_row.title)
    or (p_description is not null and p_description is distinct from current_row.description)
    or (p_avatar_url is not null and p_avatar_url is distinct from current_row.avatar_url);
  v_rules_changed :=
    (p_only_admins_can_post is not null and p_only_admins_can_post is distinct from current_row.only_admins_can_post)
    or (p_only_admins_can_add is not null and p_only_admins_can_add is distinct from current_row.only_admins_can_add)
    or (p_auto_delete_seconds is not null and p_auto_delete_seconds is distinct from current_row.auto_delete_seconds)
    or (p_allow_reactions is not null and p_allow_reactions is distinct from current_row.allow_reactions);

  if p_auto_delete_seconds is not null and p_auto_delete_seconds not in (0,3600,86400,604800,2592000) then
    raise exception using errcode='22023',message='invalid_auto_delete_seconds';
  end if;
  effective_username:=case when p_username is null then current_row.username else clean_username end;
  if coalesce(p_is_public,current_row.is_public) and coalesce(effective_username,'')='' then
    raise exception using errcode='22023',message='public_conversation_requires_username';
  end if;
  if p_username is not null and clean_username is not null and clean_username !~ '^[a-z0-9_]{3,32}$' then
    raise exception using errcode='22023',message='invalid_conversation_username';
  end if;
  if p_username is not null and clean_username is not null and exists(
    select 1 from public.conversations where lower(username)=clean_username and id<>p_conversation_id
  ) then raise exception using errcode='23505',message='username_taken'; end if;

  update public.conversations set
    title=case when p_title is null then title else coalesce(nullif(trim(p_title),''),title) end,
    description=coalesce(p_description,description),
    avatar_url=coalesce(p_avatar_url,avatar_url),
    is_public=coalesce(p_is_public,is_public),
    username=case when p_username is not null then clean_username else username end,
    join_approval=coalesce(p_join_approval,join_approval),
    only_admins_can_post=coalesce(p_only_admins_can_post,only_admins_can_post),
    only_admins_can_add=coalesce(p_only_admins_can_add,only_admins_can_add),
    auto_delete_seconds=coalesce(p_auto_delete_seconds,auto_delete_seconds),
    allow_reactions=coalesce(p_allow_reactions,allow_reactions)
  where id=p_conversation_id and type='group';

  update public.group_custom_settings
  set visibility=case
      when coalesce(p_is_public,current_row.is_public)=false then 'private'
      when coalesce(p_join_approval,current_row.join_approval)=true then 'discoverable'
      else 'public' end,
      updated_at=now(),updated_by=uid
  where conversation_id=p_conversation_id
    and visibility is distinct from case
      when coalesce(p_is_public,current_row.is_public)=false then 'private'
      when coalesce(p_join_approval,current_row.join_approval)=true then 'discoverable'
      else 'public' end;

  if p_auto_delete_seconds is not null then
    select auto_delete_seconds into v_auto_delete_seconds from public.conversations where id=p_conversation_id;
    if coalesce(v_auto_delete_seconds,0)=0 then
      delete from public.message_ttl where conversation_id=p_conversation_id;
    else
      insert into public.message_ttl(conversation_id,ttl_seconds,enabled_by,updated_at)
      values(p_conversation_id,v_auto_delete_seconds,uid,now())
      on conflict(conversation_id) do update
        set ttl_seconds=excluded.ttl_seconds,enabled_by=uid,updated_at=now();
    end if;
  end if;

  if v_visibility_changed or v_info_changed or v_rules_changed then
    insert into public.group_audit_logs(conversation_id,actor_id,action,details)
    values(p_conversation_id,uid,'settings_updated',
      jsonb_build_object('type','group','title_changed',v_info_changed,
        'visibility_changed',v_visibility_changed,'rules_changed',v_rules_changed,
        'auto_delete_seconds',coalesce(p_auto_delete_seconds,current_row.auto_delete_seconds),
        'allow_reactions',coalesce(p_allow_reactions,current_row.allow_reactions),'actor_role',v_role));
    insert into public.conversation_security_audit(conversation_id,actor_id,action,details)
    values(p_conversation_id,uid,'group_settings_updated',
      jsonb_build_object('title_changed',v_info_changed,
        'visibility_changed',v_visibility_changed,'rules_changed',v_rules_changed,'actor_role',v_role));
  end if;
end;
$function$;

revoke all on function public.update_group_display_settings(uuid,boolean,boolean) from public,anon;
grant execute on function public.update_group_display_settings(uuid,boolean,boolean) to authenticated;
revoke all on function public.update_group_settings(uuid,text,text,text,boolean,text,boolean,boolean,boolean,integer,boolean) from public,anon;
grant execute on function public.update_group_settings(uuid,text,text,text,boolean,text,boolean,boolean,boolean,integer,boolean) to authenticated;

commit;
