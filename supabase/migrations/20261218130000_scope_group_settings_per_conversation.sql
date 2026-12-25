-- Scope custom group settings to an initialized row for each conversation.
-- Existing groups created before this migration receive their own independent row.
begin;

alter table public.group_custom_settings
  add column if not exists visibility text not null default 'private',
  add column if not exists slow_mode_seconds integer not null default 0,
  add column if not exists welcome_message text not null default '',
  add column if not exists rules text not null default '',
  add column if not exists anonymous_admins_enabled boolean not null default false,
  add column if not exists group_tag text,
  add column if not exists theme_key text not null default 'default',
  add column if not exists updated_at timestamptz not null default now(),
  add column if not exists updated_by uuid;

-- conversation_id is the identity boundary: never share one settings row.
create unique index if not exists group_custom_settings_conversation_id_uidx
  on public.group_custom_settings(conversation_id);

insert into public.group_custom_settings(conversation_id)
select c.id from public.conversations c
where c.type='group'
on conflict (conversation_id) do nothing;

alter table public.group_custom_settings enable row level security;
drop policy if exists group_custom_settings_select_member on public.group_custom_settings;
create policy group_custom_settings_select_member
on public.group_custom_settings
for select to authenticated
using (private.is_conversation_member(conversation_id,(select auth.uid())));
grant select on public.group_custom_settings to authenticated;

create or replace function private.ensure_group_custom_settings_row()
returns trigger
language plpgsql
security definer
set search_path='public','private'
as $function$
begin
  if new.type='group' then
    insert into public.group_custom_settings(conversation_id)
    values(new.id)
    on conflict (conversation_id) do nothing;
  end if;
  return new;
end;
$function$;

drop trigger if exists ensure_group_custom_settings_after_insert on public.conversations;
create trigger ensure_group_custom_settings_after_insert
after insert on public.conversations
for each row execute function private.ensure_group_custom_settings_row();

create or replace function public.update_group_custom_settings(
  p_conversation_id uuid, p_slow_mode_seconds integer default null,
  p_welcome_message text default null, p_rules text default null,
  p_anonymous_admins_enabled boolean default null, p_group_tag text default null,
  p_theme_key text default null, p_visibility text default null
) returns void
language plpgsql security definer set search_path='public','private'
as $function$
declare v_role text; v_row public.group_custom_settings%rowtype;
begin
  if auth.uid() is null then
    raise exception using errcode='42501',message='not_authenticated';
  end if;
  if not exists(select 1 from public.conversations where id=p_conversation_id and type='group') then
    raise exception using errcode='22023',message='not_group';
  end if;
  v_role:=public.conversation_actor_role(p_conversation_id,auth.uid());
  if v_role is null then
    raise exception using errcode='42501',message='not_group_member';
  end if;

  -- Repair legacy/missing rows atomically before locking and updating.
  insert into public.group_custom_settings(conversation_id)
  values(p_conversation_id)
  on conflict (conversation_id) do nothing;
  select * into v_row from public.group_custom_settings
  where conversation_id=p_conversation_id for update;

  if p_slow_mode_seconds is not null or p_welcome_message is not null or p_rules is not null
     or p_visibility is not null or p_group_tag is not null or p_theme_key is not null then
    if v_role not in ('owner','admin')
       and not public.has_conversation_permission(p_conversation_id,'edit_group_rules',auth.uid()) then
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
  if p_welcome_message is not null and char_length(p_welcome_message)>500 then
    raise exception using errcode='22023',message='welcome_message_too_long';
  end if;
  if p_group_tag is not null and char_length(trim(p_group_tag))>32 then
    raise exception using errcode='22023',message='group_tag_too_long';
  end if;
  if p_theme_key is not null and p_theme_key not in ('default','blue','green','purple','rose','amber') then
    raise exception using errcode='22023',message='invalid_group_theme';
  end if;

  update public.group_custom_settings set
    slow_mode_seconds=coalesce(p_slow_mode_seconds,slow_mode_seconds),
    welcome_message=case when p_welcome_message is null then welcome_message else left(p_welcome_message,500) end,
    rules=case when p_rules is null then rules else left(p_rules,4000) end,
    anonymous_admins_enabled=coalesce(p_anonymous_admins_enabled,anonymous_admins_enabled),
    group_tag=case when p_group_tag is null then group_tag else nullif(left(trim(p_group_tag),32),'') end,
    theme_key=coalesce(p_theme_key,theme_key),
    visibility=coalesce(p_visibility,visibility),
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
      'welcome_message_changed',p_welcome_message is not null,'rules_changed',p_rules is not null,
      'anonymous_admins_enabled',p_anonymous_admins_enabled,'group_tag_changed',p_group_tag is not null,
      'theme_key',p_theme_key,'visibility',p_visibility));
end;
$function$;

revoke all on function public.update_group_custom_settings(uuid,integer,text,text,boolean,text,text,text) from public,anon;
grant execute on function public.update_group_custom_settings(uuid,integer,text,text,boolean,text,text,text) to authenticated;

commit;
