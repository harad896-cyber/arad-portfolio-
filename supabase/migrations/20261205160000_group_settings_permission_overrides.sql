begin;

-- Group-level permission switches. This table is intentionally separate from
-- channel settings and per-user/per-role permission assignments.
create table if not exists public.group_settings (
  group_id uuid not null references public.conversations(id) on delete cascade,
  permission_code text not null check (permission_code in (
    'send_messages','send_media','send_stickers','add_members',
    'create_invite_link','revoke_invite_link','pin_messages','delete_others_messages',
    'edit_group_info','mention_all','mute_member','remove_member','change_role',
    'approve_join','lock_group','delete_group','leave_group'
  )),
  enabled boolean not null default true,
  set_by uuid references auth.users(id) on delete set null,
  updated_at timestamptz not null default now(),
  primary key (group_id, permission_code)
);

create index if not exists group_settings_set_by_idx
  on public.group_settings(set_by);

create or replace function private.touch_group_settings_updated_at()
returns trigger
language plpgsql
set search_path = pg_catalog
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists group_settings_touch_updated_at on public.group_settings;
create trigger group_settings_touch_updated_at
before update on public.group_settings
for each row execute function private.touch_group_settings_updated_at();

alter table public.group_settings enable row level security;

drop policy if exists group_settings_manager_read on public.group_settings;
create policy group_settings_manager_read
on public.group_settings for select to authenticated
using (
  exists (
    select 1 from public.conversations c
    where c.id = group_settings.group_id
      and c.type = 'group'
      and public.conversation_actor_role(c.id, auth.uid()) in ('owner','admin')
  )
);

revoke all on public.group_settings from anon, authenticated;
grant select on public.group_settings to authenticated;

create or replace function public.set_group_setting(
  p_group_id uuid,
  p_permission_code text,
  p_enabled boolean
) returns void
language plpgsql
security definer
set search_path = public, private
as $$
declare
  v_actor uuid := auth.uid();
  v_type text;
begin
  if v_actor is null then
    raise exception using errcode = '42501', message = 'not_authenticated';
  end if;

  if p_permission_code not in (
    'send_messages','send_media','send_stickers','add_members',
    'create_invite_link','revoke_invite_link','pin_messages','delete_others_messages',
    'edit_group_info','mention_all','mute_member','remove_member','change_role',
    'approve_join','lock_group','delete_group','leave_group'
  ) then
    raise exception 'invalid_group_permission_code';
  end if;

  select type into v_type
  from public.conversations
  where id = p_group_id
  for update;

  if not found or v_type <> 'group' then
    raise exception 'group_not_found';
  end if;

  if not private.has_conversation_permission(
    p_group_id,
    'EDIT_GROUP_INFO'::public.conversation_permission_v2,
    v_actor
  ) then
    raise exception using errcode = '42501', message = 'permission_denied';
  end if;

  insert into public.group_settings(group_id, permission_code, enabled, set_by)
  values (p_group_id, p_permission_code, p_enabled, v_actor)
  on conflict (group_id, permission_code)
  do update set enabled = excluded.enabled, set_by = excluded.set_by,
                updated_at = now();

  insert into public.group_audit_logs(conversation_id, actor_id, action, details)
  values (
    p_group_id, v_actor, 'group_permission_setting_changed',
    jsonb_build_object(
      'permission_code', p_permission_code,
      'enabled', p_enabled
    )
  );

  insert into public.conversation_security_audit(conversation_id, actor_id, action, details)
  values (
    p_group_id, v_actor, 'group_permission_setting_changed',
    jsonb_build_object(
      'permission_code', p_permission_code,
      'enabled', p_enabled
    )
  );
end;
$$;

revoke all on function public.set_group_setting(uuid,text,boolean) from public, anon;
grant execute on function public.set_group_setting(uuid,text,boolean) to authenticated;

commit;
