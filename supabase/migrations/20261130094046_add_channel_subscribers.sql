-- Securely add existing contacts as channel subscribers.
-- Privileged writes are isolated in the non-exposed private schema. The
-- public RPC is SECURITY INVOKER and delegates only after explicit checks.
create or replace function private.add_channel_subscribers_impl(
  p_conversation_id uuid,
  p_user_ids uuid[]
)
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_actor uuid := auth.uid();
  v_type text;
  v_creator uuid;
  v_added integer := 0;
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
         from public.conversation_members cm
        where cm.conversation_id = p_conversation_id
          and cm.user_id = v_actor
          and cm.role = 'admin'
     )
     and not exists (
       select 1
         from public.conversation_admins ca
        where ca.conversation_id = p_conversation_id
          and ca.user_id = v_actor
          and ca.role in ('admin', 'owner')
     ) then
    raise exception 'Only channel owners and admins can add subscribers';
  end if;

  if coalesce(cardinality(p_user_ids), 0) = 0 then
    return 0;
  end if;

  insert into public.conversation_members (conversation_id, user_id, role)
  select p_conversation_id, candidate.user_id, 'member'
    from (select distinct unnest(p_user_ids) as user_id) candidate
    join public.profiles p on p.id = candidate.user_id
   where candidate.user_id is not null
     and not exists (
       select 1
         from public.conversation_members existing
        where existing.conversation_id = p_conversation_id
          and existing.user_id = candidate.user_id
     )
  on conflict do nothing;

  get diagnostics v_added = row_count;
  return v_added;
end;
$$;

revoke all on function private.add_channel_subscribers_impl(uuid, uuid[]) from public, anon;
grant usage on schema private to authenticated;
grant execute on function private.add_channel_subscribers_impl(uuid, uuid[]) to authenticated;

create or replace function public.add_channel_subscribers(
  p_conversation_id uuid,
  p_user_ids uuid[]
)
returns integer
language sql
security invoker
set search_path = pg_catalog, public, private
as $$
  select private.add_channel_subscribers_impl(p_conversation_id, p_user_ids);
$$;

revoke all on function public.add_channel_subscribers(uuid, uuid[]) from public, anon;
grant execute on function public.add_channel_subscribers(uuid, uuid[]) to authenticated;
