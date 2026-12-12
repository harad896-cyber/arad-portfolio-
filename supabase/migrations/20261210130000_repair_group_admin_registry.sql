begin;

-- Keep group staff roles mirrored in the registry used by
-- conversation_actor_role(). Older admin rows were present in
-- conversation_members but missing from conversation_admins, so RPCs treated
-- those users as non-members and rejected every management action.
create or replace function private.sync_group_admin_registry()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_type text;
begin
  if tg_op = 'DELETE' then
    select c.type into v_type
    from public.conversations c
    where c.id = old.conversation_id;

    if v_type = 'group' then
      delete from public.conversation_admins
      where conversation_id = old.conversation_id
        and user_id = old.user_id;
      delete from public.group_admin_permissions
      where conversation_id = old.conversation_id
        and user_id = old.user_id;
    end if;
    return old;
  end if;

  select c.type into v_type
  from public.conversations c
  where c.id = new.conversation_id;

  if v_type = 'group' then
    if new.role in ('admin', 'moderator') then
      insert into public.conversation_admins(conversation_id, user_id, role)
      values (new.conversation_id, new.user_id, new.role)
      on conflict (conversation_id, user_id)
      do update set role = excluded.role;
    else
      delete from public.conversation_admins
      where conversation_id = new.conversation_id
        and user_id = new.user_id;
    end if;

    if new.role = 'admin' then
      -- Existing custom permissions are preserved. New admins get the
      -- expected default group-edit access, which the owner can later revoke.
      insert into public.group_admin_permissions(
        conversation_id, user_id, can_add_members, can_edit_group
      )
      values (new.conversation_id, new.user_id, true, true)
      on conflict (conversation_id, user_id) do nothing;
    else
      delete from public.group_admin_permissions
      where conversation_id = new.conversation_id
        and user_id = new.user_id;
    end if;
  end if;

  return new;
end;
$$;

revoke all on function private.sync_group_admin_registry() from public, anon, authenticated;

drop trigger if exists sync_group_admin_registry on public.conversation_members;
create trigger sync_group_admin_registry
after insert or update of role or delete on public.conversation_members
for each row execute function private.sync_group_admin_registry();

-- Repair existing group staff without changing memberships or message data.
insert into public.conversation_admins(conversation_id, user_id, role)
select cm.conversation_id, cm.user_id, cm.role
from public.conversation_members cm
join public.conversations c on c.id = cm.conversation_id
where c.type = 'group'
  and cm.role in ('admin', 'moderator')
on conflict (conversation_id, user_id)
do update set role = excluded.role;

-- Backfill missing legacy admin permission rows; preserve every existing
-- custom row and its explicit permission choices.
insert into public.group_admin_permissions(
  conversation_id, user_id, can_add_members, can_edit_group
)
select cm.conversation_id, cm.user_id, true, true
from public.conversation_members cm
join public.conversations c on c.id = cm.conversation_id
where c.type = 'group' and cm.role = 'admin'
on conflict (conversation_id, user_id) do nothing;

commit;
