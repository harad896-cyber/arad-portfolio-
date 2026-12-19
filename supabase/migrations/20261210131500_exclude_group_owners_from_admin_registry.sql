begin;

-- A group creator is resolved as owner before any staff registry lookup.
-- Some legacy creation paths also store that same account as a membership
-- role='admin'. Do not mirror the creator into admin-only tables.
create or replace function private.sync_group_admin_registry()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_type text;
  v_owner uuid;
begin
  if tg_op = 'DELETE' then
    select c.type into v_type
    from public.conversations c
    where c.id = old.conversation_id;
    if v_type = 'group' then
      delete from public.conversation_admins
      where conversation_id = old.conversation_id and user_id = old.user_id;
      delete from public.group_admin_permissions
      where conversation_id = old.conversation_id and user_id = old.user_id;
    end if;
    return old;
  end if;

  select c.type, c.created_by into v_type, v_owner
  from public.conversations c
  where c.id = new.conversation_id;

  if v_type = 'group' then
    if new.user_id = v_owner then
      delete from public.conversation_admins
      where conversation_id = new.conversation_id and user_id = new.user_id;
      delete from public.group_admin_permissions
      where conversation_id = new.conversation_id and user_id = new.user_id;
      return new;
    end if;

    if new.role in ('admin', 'moderator') then
      insert into public.conversation_admins(conversation_id, user_id, role)
      values (new.conversation_id, new.user_id, new.role)
      on conflict (conversation_id, user_id)
      do update set role = excluded.role;
    else
      delete from public.conversation_admins
      where conversation_id = new.conversation_id and user_id = new.user_id;
    end if;

    if new.role = 'admin' then
      insert into public.group_admin_permissions(
        conversation_id, user_id, can_add_members, can_edit_group
      )
      values (new.conversation_id, new.user_id, true, true)
      on conflict (conversation_id, user_id) do nothing;
    else
      delete from public.group_admin_permissions
      where conversation_id = new.conversation_id and user_id = new.user_id;
    end if;
  end if;
  return new;
end;
$$;

revoke all on function private.sync_group_admin_registry() from public, anon, authenticated;

-- Remove only the creator's accidental duplicate staff records.
delete from public.conversation_admins ca
using public.conversations c
where c.id = ca.conversation_id
  and c.type = 'group'
  and ca.user_id = c.created_by;

delete from public.group_admin_permissions gap
using public.conversations c
where c.id = gap.conversation_id
  and c.type = 'group'
  and gap.user_id = c.created_by;

-- Backfill only real non-owner admins/moderators.
insert into public.conversation_admins(conversation_id, user_id, role)
select cm.conversation_id, cm.user_id, cm.role
from public.conversation_members cm
join public.conversations c on c.id = cm.conversation_id
where c.type = 'group'
  and cm.user_id <> c.created_by
  and cm.role in ('admin', 'moderator')
on conflict (conversation_id, user_id)
do update set role = excluded.role;

insert into public.group_admin_permissions(
  conversation_id, user_id, can_add_members, can_edit_group
)
select cm.conversation_id, cm.user_id, true, true
from public.conversation_members cm
join public.conversations c on c.id = cm.conversation_id
where c.type = 'group'
  and cm.user_id <> c.created_by
  and cm.role = 'admin'
on conflict (conversation_id, user_id) do nothing;

commit;
