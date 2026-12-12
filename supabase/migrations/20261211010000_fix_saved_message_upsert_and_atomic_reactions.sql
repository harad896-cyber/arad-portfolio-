-- Make the saved-message upsert conflict target inferable by PostgREST/PostgreSQL.
-- A full unique index still permits multiple NULL source_message_id values.
drop index if exists public.saved_messages_user_source_unique;
create unique index saved_messages_user_source_unique
  on public.saved_messages (user_id, source_message_id);

-- Perform reaction toggles using the authenticated identity on the server.
-- This avoids trusting a client-supplied user_id and keeps delete/insert atomic.
create or replace function public.toggle_message_reaction(
  p_message_id uuid,
  p_reaction text
)
returns boolean
language plpgsql
security definer
set search_path = public, private
as $$
declare
  v_user_id uuid := auth.uid();
  v_conversation_id uuid;
  v_existing text;
begin
  if v_user_id is null then
    raise exception 'authentication_required' using errcode = '42501';
  end if;
  if p_reaction is null or length(trim(p_reaction)) = 0 or length(p_reaction) > 32 then
    raise exception 'invalid_reaction';
  end if;

  select m.conversation_id into v_conversation_id
  from public.messages m where m.id = p_message_id;
  if v_conversation_id is null then
    raise exception 'message_not_found' using errcode = 'P0002';
  end if;

  if not exists (
    select 1 from public.conversation_members cm
    where cm.conversation_id = v_conversation_id and cm.user_id = v_user_id
  ) then
    raise exception 'conversation_membership_required' using errcode = '42501';
  end if;

  if not private.has_conversation_permission(
    v_conversation_id, 'REACT'::conversation_permission_v2, v_user_id
  ) then
    raise exception 'reaction_not_allowed' using errcode = '42501';
  end if;

  select mr.reaction into v_existing
  from public.message_reactions mr
  where mr.message_id = p_message_id and mr.user_id = v_user_id;

  if v_existing = p_reaction then
    delete from public.message_reactions
    where message_id = p_message_id and user_id = v_user_id;
    return false;
  end if;

  insert into public.message_reactions(message_id, user_id, reaction)
  values (p_message_id, v_user_id, p_reaction)
  on conflict (message_id, user_id)
  do update set reaction = excluded.reaction, created_at = now();
  return true;
end;
$$;

revoke all on function public.toggle_message_reaction(uuid, text) from public, anon;
grant execute on function public.toggle_message_reaction(uuid, text) to authenticated;
notify pgrst, 'reload schema';
