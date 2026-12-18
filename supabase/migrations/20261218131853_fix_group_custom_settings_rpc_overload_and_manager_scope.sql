begin;

-- Keep one PostgREST RPC signature. The parallel uuid,text,integer overload made
-- named-argument calls ambiguous and prevented group settings from saving.
drop function if exists public.update_group_custom_settings(uuid,text,integer,text,text,boolean,text,text);
drop function if exists public.update_group_custom_settings(uuid,integer,text,text,boolean,text,text,text);

create function public.update_group_custom_settings(
  p_conversation_id uuid,
  p_slow_mode_seconds integer default null,
  p_welcome_message text default null,
  p_rules text default null,
  p_anonymous_admins_enabled boolean default null,
  p_group_tag text default null,
  p_theme_key text default null,
  p_visibility text default null
) returns void
language plpgsql security definer
set search_path='public','private'
as $function$
declare
  v_role text;
  v_before public.group_custom_settings%rowtype;
  v_tag text;
begin
  if auth.uid() is null then
    raise exception using errcode='42501',message='not_authenticated';
  end if;
  if not exists(select 1 from public.conversations where id=p_conversation_id and type='group') then
    raise exception using errcode='22023',message='not_group';
  end if;
  v_role:=public.conversation_actor_role(p_conversation_id,auth.uid());
  if v_role not in ('owner','admin') then
    raise exception using errcode='42501',message='group_settings_owner_admin_only';
  end if;

  insert into public.group_custom_settings(conversation_id)
  values(p_conversation_id) on conflict (conversation_id) do nothing;
  select * into v_before from public.group_custom_settings
  where conversation_id=p_conversation_id for update;

  if p_slow_mode_seconds is not null and p_slow_mode_seconds not in (0,5,10,15,30,60,120,300,600) then
    raise exception using errcode='22023',message='invalid_slow_mode_seconds';
  end if;
  if p_welcome_message is not null and char_length(p_welcome_message)>500 then
    raise exception using errcode='22023',message='welcome_message_too_long';
  end if;
  if p_rules is not null and char_length(p_rules)>4000 then
    raise exception using errcode='22023',message='group_rules_too_long';
  end if;
  if p_visibility is not null and p_visibility not in ('private','public','discoverable') then
    raise exception using errcode='22023',message='invalid_group_visibility';
  end if;
  if p_group_tag is not null and char_length(trim(p_group_tag))>32 then
    raise exception using errcode='22023',message='group_tag_too_long';
  end if;
  v_tag:=case when p_group_tag is null then v_before.group_tag
    else nullif(left(trim(p_group_tag),32),'') end;
  if p_theme_key is not null and p_theme_key !~ '^[a-z0-9_-]{1,32}$' then
    raise exception using errcode='22023',message='invalid_group_theme';
  end if;

  update public.group_custom_settings
  set slow_mode_seconds=coalesce(p_slow_mode_seconds,v_before.slow_mode_seconds),
      welcome_message=coalesce(p_welcome_message,v_before.welcome_message),
      rules=coalesce(p_rules,v_before.rules),
      anonymous_admins_enabled=coalesce(p_anonymous_admins_enabled,v_before.anonymous_admins_enabled),
      group_tag=v_tag,
      theme_key=coalesce(p_theme_key,v_before.theme_key),
      visibility=coalesce(p_visibility,v_before.visibility),
      updated_at=now(),updated_by=auth.uid()
  where conversation_id=p_conversation_id;

  if p_visibility is not null then
    update public.conversations
    set is_public=(p_visibility<>'private'),join_approval=(p_visibility='discoverable')
    where id=p_conversation_id and type='group';
  end if;

  insert into public.group_audit_logs(conversation_id,actor_id,action,details)
  values(p_conversation_id,auth.uid(),'group_custom_settings_updated',
    jsonb_build_object('slow_mode_seconds',p_slow_mode_seconds,
      'welcome_message_changed',p_welcome_message is not null,
      'rules_changed',p_rules is not null,
      'anonymous_admins_enabled',p_anonymous_admins_enabled,
      'group_tag_changed',p_group_tag is not null,
      'theme_key',p_theme_key,'visibility',p_visibility));
end;
$function$;

revoke all on function public.update_group_custom_settings(uuid,integer,text,text,boolean,text,text,text) from public,anon;
grant execute on function public.update_group_custom_settings(uuid,integer,text,text,boolean,text,text,text) to authenticated;

commit;
