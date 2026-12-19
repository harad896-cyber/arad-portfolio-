-- Enforce group slow mode at the database boundary and expose scoped custom settings.
-- The messages INSERT RLS policy already delegates to private.can_send_conversation_message.

create or replace function private.can_send_conversation_message(
  p_chat_id uuid, p_user_id uuid, p_message_type text
) returns boolean
language plpgsql stable security definer set search_path=''
as $function$
declare
  v_type text; v_role text; v_permission text; v_enabled boolean;
  v_legacy_enabled boolean; v_slow_seconds integer := 0; v_last_sent timestamptz;
begin
  if p_chat_id is null or p_user_id is null then return false; end if;
  select c.type into v_type from public.conversations c where c.id=p_chat_id;
  if not found or v_type not in ('group','channel') then return false; end if;
  v_role:=public.conversation_actor_role(p_chat_id,p_user_id);
  if v_role is null then return false; end if;
  v_permission:=case
    when lower(coalesce(p_message_type,'text')) in ('sticker','stickers','gif','giphy','animation') then 'send_stickers'
    when lower(coalesce(p_message_type,'text')) in ('image','photo','video','short_video','audio','voice','file','document','attachment') then 'send_media'
    else 'send_messages' end;
  if v_type='channel' then
    if v_role in ('owner','admin') then return true; end if;
    if v_role<>'publisher' then return false; end if;
    if v_permission='send_stickers' then v_permission:='send_media'; end if;
    select cs.enabled into v_enabled from public.channel_settings cs
      where cs.chat_id=p_chat_id and cs.permission_code=v_permission;
    if found and not coalesce(v_enabled,false) then return false; end if;
    select rp.enabled into v_enabled from public.conversation_role_permissions rp
      where rp.conversation_id=p_chat_id and rp.role='publisher'
        and rp.permission_key=v_permission limit 1;
    if found and not coalesce(v_enabled,false) then return false; end if;
    return true;
  end if;
  if v_role in ('owner','admin') then return true; end if;
  if v_role not in ('member','moderator') then return false; end if;
  select gs.enabled into v_enabled from public.group_settings gs
    where gs.chat_id=p_chat_id and gs.permission_code=v_permission;
  if found and not coalesce(v_enabled,false) then return false; end if;
  if not found then
    select case v_permission
      when 'send_messages' then coalesce(c.group_allow_member_text,true)
      when 'send_media' then coalesce(c.group_allow_member_media,true)
      when 'send_stickers' then coalesce(c.group_allow_member_stickers_gifs,true)
      else false end into v_legacy_enabled
    from public.conversations c where c.id=p_chat_id and c.type='group';
    if not coalesce(v_legacy_enabled,false) then return false; end if;
  end if;
  select coalesce(gcs.slow_mode_seconds,0) into v_slow_seconds
    from public.group_custom_settings gcs where gcs.conversation_id=p_chat_id;
  if coalesce(v_slow_seconds,0)>0 then
    select max(m.created_at) into v_last_sent from public.messages m
    where m.conversation_id=p_chat_id and m.sender_id=p_user_id
      and m.deleted_at is null and m.message_type<>'system';
    if v_last_sent is not null and v_last_sent>now()-make_interval(secs=>v_slow_seconds) then return false; end if;
  end if;
  return true;
end;
$function$;

-- Serialize each sender's insert so two concurrent requests cannot bypass Slow Mode.
create or replace function private.enforce_group_slow_mode_before_insert()
returns trigger language plpgsql security definer set search_path=''
as $function$
declare v_type text; v_role text; v_seconds integer:=0; v_last timestamptz; v_retry integer;
begin
  select c.type into v_type from public.conversations c where c.id=new.conversation_id;
  if v_type is distinct from 'group' then return new; end if;
  v_role:=public.conversation_actor_role(new.conversation_id,new.sender_id);
  if v_role is null or v_role in ('owner','admin') then return new; end if;
  if v_role not in ('member','moderator') then
    raise exception using errcode='42501',message='group_message_not_permitted';
  end if;
  select coalesce(s.slow_mode_seconds,0) into v_seconds from public.group_custom_settings s
    where s.conversation_id=new.conversation_id;
  if coalesce(v_seconds,0)<=0 then return new; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(new.conversation_id::text||':'||new.sender_id::text,0));
  select max(m.created_at) into v_last from public.messages m
    where m.conversation_id=new.conversation_id and m.sender_id=new.sender_id
      and m.deleted_at is null and m.message_type<>'system';
  if v_last is not null and v_last>clock_timestamp()-make_interval(secs=>v_seconds) then
    v_retry:=greatest(1,ceil(extract(epoch from (v_last+make_interval(secs=>v_seconds)-clock_timestamp())))::integer);
    raise exception using errcode='54000',message='slow_mode_active',detail=v_retry::text;
  end if;
  return new;
end;
$function$;
drop trigger if exists enforce_group_slow_mode_before_insert on public.messages;
create trigger enforce_group_slow_mode_before_insert before insert on public.messages
for each row execute function private.enforce_group_slow_mode_before_insert();

create or replace function public.update_group_custom_settings(
  p_conversation_id uuid, p_slow_mode_seconds integer default null,
  p_welcome_message text default null, p_rules text default null,
  p_anonymous_admins_enabled boolean default null, p_group_tag text default null,
  p_theme_key text default null, p_visibility text default null
) returns void language plpgsql security definer set search_path='public','private'
as $function$
declare v_role text; v_row public.group_custom_settings%rowtype;
begin
  if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  select * into v_row from public.group_custom_settings where conversation_id=p_conversation_id for update;
  if not found then raise exception using errcode='P0002',message='group_custom_settings_not_found'; end if;
  if not exists(select 1 from public.conversations where id=p_conversation_id and type='group') then
    raise exception using errcode='22023',message='not_group';
  end if;
  v_role:=public.conversation_actor_role(p_conversation_id,auth.uid());
  if v_role is null then raise exception using errcode='42501',message='not_group_member'; end if;
  if p_slow_mode_seconds is not null or p_welcome_message is not null or p_rules is not null
     or p_visibility is not null or p_group_tag is not null or p_theme_key is not null then
    if v_role not in ('owner','admin') and not public.has_conversation_permission(p_conversation_id,'edit_group_rules',auth.uid()) then
      raise exception using errcode='42501',message='edit_group_rules_not_permitted';
    end if;
  end if;
  if p_anonymous_admins_enabled is not null and v_role<>'owner'
     and not public.has_conversation_permission(p_conversation_id,'anonymous_admin',auth.uid()) then
    raise exception using errcode='42501',message='anonymous_admin_not_permitted';
  end if;
  if p_slow_mode_seconds is not null and p_slow_mode_seconds not in (0,5,10,15,30,60,120,300) then
    raise exception using errcode='22023',message='invalid_slow_mode_seconds';
  end if;
  if p_visibility is not null and p_visibility not in ('private','public','discoverable') then
    raise exception using errcode='22023',message='invalid_group_visibility';
  end if;
  if p_theme_key is not null and p_theme_key !~ '^[a-z0-9_-]{1,32}$' then
    raise exception using errcode='22023',message='invalid_group_theme';
  end if;
  update public.group_custom_settings set
    slow_mode_seconds=coalesce(p_slow_mode_seconds,slow_mode_seconds),
    welcome_message=case when p_welcome_message is null then welcome_message else left(p_welcome_message,1000) end,
    rules=case when p_rules is null then rules else left(p_rules,4000) end,
    anonymous_admins_enabled=coalesce(p_anonymous_admins_enabled,anonymous_admins_enabled),
    group_tag=case when p_group_tag is null then group_tag else nullif(left(trim(p_group_tag),48),'') end,
    theme_key=coalesce(p_theme_key,theme_key), visibility=coalesce(p_visibility,visibility),
    updated_at=now(),updated_by=auth.uid() where conversation_id=p_conversation_id;
  if p_visibility is not null then
    update public.conversations set is_public=(p_visibility<>'private'),join_approval=(p_visibility='discoverable')
      where id=p_conversation_id and type='group';
  end if;
  insert into public.group_audit_logs(conversation_id,actor_id,action,details)
  values(p_conversation_id,auth.uid(),'group_custom_settings_updated',
    jsonb_build_object('slow_mode_seconds',p_slow_mode_seconds,
      'welcome_message_changed',p_welcome_message is not null,'rules_changed',p_rules is not null,
      'anonymous_admins_enabled',p_anonymous_admins_enabled,'group_tag_changed',p_group_tag is not null,
      'theme_key',p_theme_key,'visibility',p_visibility));
end;
$function$;
revoke all on function public.update_group_custom_settings(uuid,integer,text,text,boolean,text,text,text) from public,anon;
grant execute on function public.update_group_custom_settings(uuid,integer,text,text,boolean,text,text,text) to authenticated;
