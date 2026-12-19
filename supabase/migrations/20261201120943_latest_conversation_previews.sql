-- GapResan: fetch one current preview per conversation without a global row cap.
-- SECURITY INVOKER preserves the caller's existing messages/conversation_members RLS.
begin;

create or replace function public.get_conversation_latest_messages(
  p_conversation_ids uuid[] default null
)
returns table (
  id uuid,
  conversation_id uuid,
  sender_id uuid,
  body text,
  message_type text,
  created_at timestamptz,
  read_at timestamptz,
  deleted_at timestamptz
)
language sql
stable
security invoker
set search_path = pg_catalog, public
as $$
  select distinct on (m.conversation_id)
    m.id,
    m.conversation_id,
    m.sender_id,
    m.body,
    m.message_type,
    m.created_at,
    m.read_at,
    m.deleted_at
  from public.messages as m
  where m.deleted_at is null
    and (p_conversation_ids is null or m.conversation_id = any(p_conversation_ids))
    and exists (
      select 1
      from public.conversation_members as cm
      where cm.conversation_id = m.conversation_id
        and cm.user_id = (select auth.uid())
    )
  order by m.conversation_id, m.created_at desc, m.id desc;
$$;

revoke all on function public.get_conversation_latest_messages(uuid[]) from public, anon;
grant execute on function public.get_conversation_latest_messages(uuid[]) to authenticated;

commit;
