-- Explicitly clear group/channel avatars. update_group_settings intentionally
-- treats NULL as "leave unchanged", so deletion needs a dedicated RPC.
create or replace function private.clear_conversation_avatar_impl(
  p_conversation_id uuid
)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_actor uuid := auth.uid();
  v_type text;
begin
  if v_actor is null then
    raise exception 'Authentication required';
  end if;

  select c.type
    into v_type
    from public.conversations c
   where c.id = p_conversation_id
   for update;

  if not found or v_type not in ('group', 'channel') then
    raise exception 'Conversation not found';
  end if;

  if v_type = 'group' then
    if not public.has_group_admin_permission(p_conversation_id, 'can_edit_group') then
      raise exception 'Group edit permission required';
    end if;
  elsif v_type = 'channel' then
    if not public.is_conversation_admin(p_conversation_id) then
      raise exception 'Channel admin permission required';
    end if;
  end if;

  update public.conversations
     set avatar_url = null
   where id = p_conversation_id;

  insert into public.group_audit_logs(conversation_id, actor_id, action, details)
  values (
    p_conversation_id,
    v_actor,
    'settings_updated',
    jsonb_build_object('avatar_removed', true)
  );

  return true;
end;
$$;

create or replace function public.clear_conversation_avatar(
  p_conversation_id uuid
)
returns boolean
language sql
security invoker
set search_path = pg_catalog, public, private
as $$
  select private.clear_conversation_avatar_impl(p_conversation_id);
$$;

revoke all on function private.clear_conversation_avatar_impl(uuid) from public, anon;
grant usage on schema private to authenticated;
grant execute on function private.clear_conversation_avatar_impl(uuid) to authenticated;
revoke all on function public.clear_conversation_avatar(uuid) from public, anon;
grant execute on function public.clear_conversation_avatar(uuid) to authenticated;
