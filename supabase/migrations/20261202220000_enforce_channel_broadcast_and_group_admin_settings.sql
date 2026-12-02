begin;

-- A channel is a broadcast feed. Enforce this at the database boundary for
-- every insert path (Flutter, REST, RPC, or a stale client permission cache).
create or replace function private.enforce_channel_admin_posting()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_type text;
  v_role text;
  v_actor uuid := auth.uid();
begin
  if coalesce(auth.role(), '') = 'service_role' then
    return new;
  end if;

  select c.type
    into v_type
    from public.conversations c
   where c.id = new.conversation_id;

  if v_type = 'channel' then
    if v_actor is null or new.sender_id is distinct from v_actor then
      raise exception using errcode = '42501', message = 'channel_admins_only';
    end if;

    v_role := public.conversation_actor_role(new.conversation_id, v_actor);
    if coalesce(v_role, '') not in ('owner', 'admin') then
      raise exception using errcode = '42501', message = 'channel_admins_only';
    end if;
  end if;

  return new;
end;
$$;

drop trigger if exists messages_channel_admin_only on public.messages;
drop trigger if exists a_enforce_channel_admin_only on public.messages;
create trigger a_enforce_channel_admin_only
before insert on public.messages
for each row
execute function private.enforce_channel_admin_posting();

revoke all on function private.enforce_channel_admin_posting() from public, anon, authenticated;

-- Group profile and security settings are management-only. Even if a group
-- previously allowed all members to edit its info, ordinary members cannot
-- change membership/privacy/posting controls through direct table updates.
create or replace function private.enforce_group_settings_manager()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_role text;
begin
  if old.type <> 'group' then
    return new;
  end if;

  if coalesce(auth.role(), '') = 'service_role' then
    return new;
  end if;

  if new.title is not distinct from old.title
     and new.description is not distinct from old.description
     and new.avatar_url is not distinct from old.avatar_url
     and new.is_public is not distinct from old.is_public
     and new.username is not distinct from old.username
     and new.join_approval is not distinct from old.join_approval
     and new.only_admins_can_post is not distinct from old.only_admins_can_post
     and new.only_admins_can_add is not distinct from old.only_admins_can_add
     and new.auto_delete_seconds is not distinct from old.auto_delete_seconds
     and new.allow_reactions is not distinct from old.allow_reactions then
    return new;
  end if;

  v_role := public.conversation_actor_role(old.id, auth.uid());
  if coalesce(v_role, '') not in ('owner', 'admin') then
    raise exception using errcode = '42501', message = 'group_admins_only';
  end if;

  return new;
end;
$$;

drop trigger if exists a_enforce_group_settings_manager on public.conversations;
create trigger a_enforce_group_settings_manager
before update on public.conversations
for each row
execute function private.enforce_group_settings_manager();

revoke all on function private.enforce_group_settings_manager() from public, anon, authenticated;

-- Keep the persisted channel flags consistent with broadcast-only semantics.
update public.conversations
   set only_admins_can_post = true,
       only_admins_can_add = true
 where type = 'channel'
   and (only_admins_can_post is distinct from true
        or only_admins_can_add is distinct from true);

commit;
