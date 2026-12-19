begin;

-- Keep a distinct history for ordinary removals and voluntary departures.
-- A banned member is recorded by ban_group_member and must remain in the
-- separate group_banned_members list, so this trigger intentionally skips it.
create or replace function private.audit_group_member_departure()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := auth.uid();
  v_type text;
  v_owner uuid;
begin
  if v_actor is null then
    return old;
  end if;

  select c.type, c.created_by
    into v_type, v_owner
    from public.conversations c
   where c.id = old.conversation_id;

  if v_type is distinct from 'group' or v_owner = old.user_id or old.role = 'owner' then
    return old;
  end if;

  if exists (
    select 1
      from public.group_banned_members b
     where b.conversation_id = old.conversation_id
       and b.user_id = old.user_id
  ) then
    return old;
  end if;

  -- A removed administrator must not keep an orphaned admin registry row.
  delete from public.conversation_admins
   where conversation_id = old.conversation_id
     and user_id = old.user_id;

  insert into public.group_audit_logs (
    conversation_id, actor_id, action, target_user_id, details
  ) values (
    old.conversation_id,
    v_actor,
    case when v_actor = old.user_id then 'member_left' else 'member_removed' end,
    old.user_id,
    jsonb_build_object(
      'previous_role', coalesce(old.role, 'member'),
      'source', 'conversation_member_delete'
    )
  );

  return old;
end;
$$;

revoke all on function private.audit_group_member_departure() from public, anon, authenticated;

drop trigger if exists group_member_departure_audit on public.conversation_members;
create trigger group_member_departure_audit
after delete on public.conversation_members
for each row execute function private.audit_group_member_departure();

-- Owner-only read API. It returns the most recent ordinary removal per user,
-- excluding people who have since rejoined or are currently banned.
create or replace function public.list_group_removed_members(p_conversation_id uuid)
returns table (
  user_id uuid,
  removed_at timestamptz,
  removed_by uuid,
  previous_role text
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception using errcode = '42501', message = 'not_authenticated';
  end if;

  if not exists (
    select 1
      from public.conversations c
     where c.id = p_conversation_id
       and c.type = 'group'
       and c.created_by = auth.uid()
  ) then
    raise exception using errcode = '42501', message = 'owner_only';
  end if;

  return query
  with latest_removals as (
    select distinct on (l.target_user_id)
      l.target_user_id,
      l.created_at,
      l.actor_id,
      coalesce(l.details ->> 'previous_role', 'member') as previous_role
    from public.group_audit_logs l
    where l.conversation_id = p_conversation_id
      and l.action = 'member_removed'
      and l.target_user_id is not null
    order by l.target_user_id, l.created_at desc
  )
  select
    r.target_user_id,
    r.created_at,
    r.actor_id,
    r.previous_role
  from latest_removals r
  where not exists (
    select 1
      from public.conversation_members cm
     where cm.conversation_id = p_conversation_id
       and cm.user_id = r.target_user_id
  )
    and not exists (
    select 1
      from public.group_banned_members b
     where b.conversation_id = p_conversation_id
       and b.user_id = r.target_user_id
  )
  order by r.created_at desc;
end;
$$;

revoke all on function public.list_group_removed_members(uuid) from public, anon;
grant execute on function public.list_group_removed_members(uuid) to authenticated;

-- Restore only a previously removed, non-banned user. Restoration always
-- starts with the safe 'member' role; admin rights are never restored.
create or replace function public.restore_group_member(
  p_conversation_id uuid,
  p_user_id uuid
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception using errcode = '42501', message = 'not_authenticated';
  end if;

  if p_user_id is null or p_user_id = auth.uid() then
    raise exception using errcode = '22023', message = 'invalid_restore_target';
  end if;

  if not exists (
    select 1
      from public.conversations c
     where c.id = p_conversation_id
       and c.type = 'group'
       and c.created_by = auth.uid()
  ) then
    raise exception using errcode = '42501', message = 'owner_only';
  end if;

  if exists (
    select 1 from public.group_banned_members b
     where b.conversation_id = p_conversation_id
       and b.user_id = p_user_id
  ) then
    raise exception using errcode = '42501', message = 'member_is_banned_unban_first';
  end if;

  if exists (
    select 1 from public.conversation_members cm
     where cm.conversation_id = p_conversation_id
       and cm.user_id = p_user_id
  ) then
    return false;
  end if;

  if not exists (
    select 1 from public.group_audit_logs l
     where l.conversation_id = p_conversation_id
       and l.target_user_id = p_user_id
       and l.action = 'member_removed'
  ) then
    raise exception using errcode = '22023', message = 'member_not_in_removed_history';
  end if;

  if not exists (select 1 from auth.users u where u.id = p_user_id) then
    raise exception using errcode = '22023', message = 'user_no_longer_exists';
  end if;

  insert into public.conversation_members (conversation_id, user_id, role)
  values (p_conversation_id, p_user_id, 'member')
  on conflict (conversation_id, user_id) do nothing;

  return found;
end;
$$;

revoke all on function public.restore_group_member(uuid, uuid) from public, anon;
grant execute on function public.restore_group_member(uuid, uuid) to authenticated;

commit;

-- Rollback (manual, non-destructive):
-- drop function if exists public.restore_group_member(uuid, uuid);
-- drop function if exists public.list_group_removed_members(uuid);
-- drop trigger if exists group_member_departure_audit on public.conversation_members;
-- drop function if exists private.audit_group_member_departure();
-- Existing audit history remains available in group_audit_logs.
