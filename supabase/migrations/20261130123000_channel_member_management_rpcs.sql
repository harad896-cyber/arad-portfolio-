-- Owner-controlled channel subscriber removal and admin role management.
-- All membership writes are performed in private SECURITY DEFINER functions
-- after checking the authenticated actor and the channel ownership boundary.

create or replace function private.remove_channel_subscriber_impl(
  p_conversation_id uuid,
  p_user_id uuid
)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_actor uuid := auth.uid();
  v_type text;
  v_creator uuid;
begin
  if v_actor is null then
    raise exception 'Authentication required';
  end if;

  select c.type, c.created_by
    into v_type, v_creator
    from public.conversations c
   where c.id = p_conversation_id
   for update;

  if not found or v_type <> 'channel' then
    raise exception 'Channel not found';
  end if;

  if v_creator is distinct from v_actor
     and not exists (
       select 1
         from public.conversation_admins ca
        where ca.conversation_id = p_conversation_id
          and ca.user_id = v_actor
          and ca.role in ('owner', 'admin')
     )
     and not exists (
       select 1
         from public.conversation_members cm
        where cm.conversation_id = p_conversation_id
          and cm.user_id = v_actor
          and cm.role in ('owner', 'admin')
     ) then
    raise exception 'Only channel owners and admins can remove subscribers';
  end if;

  if p_user_id is null or p_user_id = v_creator then
    raise exception 'Cannot remove channel owner';
  end if;

  delete from public.conversation_admins
   where conversation_id = p_conversation_id
     and user_id = p_user_id;

  delete from public.conversation_members
   where conversation_id = p_conversation_id
     and user_id = p_user_id;

  return found;
end;
$$;

create or replace function public.remove_channel_subscriber(
  p_conversation_id uuid,
  p_user_id uuid
)
returns boolean
language sql
security invoker
set search_path = pg_catalog, public, private
as $$
  select private.remove_channel_subscriber_impl(p_conversation_id, p_user_id);
$$;

revoke all on function private.remove_channel_subscriber_impl(uuid, uuid) from public, anon;
grant usage on schema private to authenticated;
grant execute on function private.remove_channel_subscriber_impl(uuid, uuid) to authenticated;
revoke all on function public.remove_channel_subscriber(uuid, uuid) from public, anon;
grant execute on function public.remove_channel_subscriber(uuid, uuid) to authenticated;

create or replace function private.set_channel_member_role_impl(
  p_conversation_id uuid,
  p_user_id uuid,
  p_role text
)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_actor uuid := auth.uid();
  v_type text;
  v_creator uuid;
begin
  if v_actor is null then
    raise exception 'Authentication required';
  end if;

  if p_role is null or p_role not in ('admin', 'member') then
    raise exception 'Invalid channel member role';
  end if;

  select c.type, c.created_by
    into v_type, v_creator
    from public.conversations c
   where c.id = p_conversation_id
   for update;

  if not found or v_type <> 'channel' then
    raise exception 'Channel not found';
  end if;

  if v_creator is distinct from v_actor then
    raise exception 'Only the channel owner can manage channel admins';
  end if;

  if p_user_id is null or p_user_id = v_creator then
    raise exception 'Cannot change channel owner role';
  end if;

  if not exists (
    select 1 from public.conversation_members cm
     where cm.conversation_id = p_conversation_id
       and cm.user_id = p_user_id
  ) then
    raise exception 'Channel subscriber not found';
  end if;

  if p_role = 'admin' then
    insert into public.conversation_admins (conversation_id, user_id, role)
    values (p_conversation_id, p_user_id, 'admin')
    on conflict (conversation_id, user_id)
    do update set role = excluded.role;
  else
    delete from public.conversation_admins
     where conversation_id = p_conversation_id
       and user_id = p_user_id;
    update public.conversation_members
       set role = 'member'
     where conversation_id = p_conversation_id
       and user_id = p_user_id
       and role = 'admin';
  end if;

  return true;
end;
$$;

create or replace function public.set_channel_member_role(
  p_conversation_id uuid,
  p_user_id uuid,
  p_role text
)
returns boolean
language sql
security invoker
set search_path = pg_catalog, public, private
as $$
  select private.set_channel_member_role_impl(p_conversation_id, p_user_id, p_role);
$$;

revoke all on function private.set_channel_member_role_impl(uuid, uuid, text) from public, anon;
grant execute on function private.set_channel_member_role_impl(uuid, uuid, text) to authenticated;
revoke all on function public.set_channel_member_role(uuid, uuid, text) from public, anon;
grant execute on function public.set_channel_member_role(uuid, uuid, text) to authenticated;
