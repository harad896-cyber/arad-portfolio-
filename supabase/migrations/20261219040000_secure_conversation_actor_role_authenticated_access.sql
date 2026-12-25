-- Restore authenticated execution without exposing arbitrary users' roles.
-- conversation_actor_role is SECURITY DEFINER to avoid recursive RLS on membership
-- tables; its body now binds every authenticated lookup to auth.uid().
create or replace function public.conversation_actor_role(
  p_conversation_id uuid,
  p_user_id uuid default auth.uid()
)
returns text
language plpgsql
stable
security definer
set search_path = ''
as $function$
declare
  v_type text;
  v_owner uuid;
  v_role text;
begin
  if auth.uid() is null or p_user_id is distinct from auth.uid() then
    return null;
  end if;

  select type, created_by into v_type, v_owner
  from public.conversations
  where id = p_conversation_id;

  if not found or v_type not in ('group', 'channel') then
    return null;
  end if;

  if v_owner = auth.uid() then
    return 'owner';
  end if;

  if exists (
    select 1 from public.group_banned_members
    where conversation_id = p_conversation_id and user_id = auth.uid()
  ) then
    return null;
  end if;

  select role into v_role
  from public.conversation_admins
  where conversation_id = p_conversation_id and user_id = auth.uid()
  limit 1;

  if v_type = 'channel' and v_role in ('admin', 'publisher', 'moderator') then
    return v_role;
  end if;
  if v_type = 'group' and v_role in ('admin', 'moderator') then
    return v_role;
  end if;

  select role into v_role
  from public.conversation_members
  where conversation_id = p_conversation_id and user_id = auth.uid()
  limit 1;

  if v_type = 'channel' and v_role in ('member', 'subscriber') then
    return 'subscriber';
  end if;
  if v_type = 'group' and v_role = 'member' then
    return 'member';
  end if;

  return null;
end;
$function$;

revoke all on function public.conversation_actor_role(uuid, uuid) from public, anon, authenticated;
grant execute on function public.conversation_actor_role(uuid, uuid) to authenticated, service_role;
