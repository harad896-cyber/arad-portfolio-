-- Per-account chat history clearing.
-- Messages remain available to other conversation members; only the caller's
-- message_user_deletions markers are written. Home previews and unread counts
-- must honor the same per-user visibility rule as the message timeline.

begin;

create or replace function public.clear_conversation_history_for_me(
  p_conversation_id uuid
)
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_uid uuid := auth.uid();
  v_hidden_count integer := 0;
begin
  if v_uid is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;

  if not exists (
    select 1
      from public.conversation_members cm
     where cm.conversation_id = p_conversation_id
       and cm.user_id = v_uid
  ) then
    raise exception 'conversation membership required' using errcode = '42501';
  end if;

  insert into public.message_user_deletions (message_id, user_id)
  select m.id, v_uid
    from public.messages m
   where m.conversation_id = p_conversation_id
     and m.deleted_at is null
  on conflict (message_id, user_id) do nothing;

  get diagnostics v_hidden_count = row_count;

  -- Clearing the timeline also clears this account's unread state for the
  -- same messages. It does not publish read receipts to other members.
  insert into public.message_reads (message_id, user_id, read_at)
  select m.id, v_uid, now()
    from public.messages m
   where m.conversation_id = p_conversation_id
     and m.sender_id <> v_uid
     and m.deleted_at is null
  on conflict (message_id, user_id) do nothing;

  return v_hidden_count;
end;
$function$;

revoke all on function public.clear_conversation_history_for_me(uuid)
  from public, anon;
grant execute on function public.clear_conversation_history_for_me(uuid)
  to authenticated;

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
as $function$
  select distinct on (m.conversation_id)
    m.id,
    m.conversation_id,
    m.sender_id,
    m.body,
    m.message_type,
    m.created_at,
    m.read_at,
    m.deleted_at
  from public.messages m
  where m.deleted_at is null
    and (p_conversation_ids is null or m.conversation_id = any(p_conversation_ids))
    and exists (
      select 1
        from public.conversation_members cm
       where cm.conversation_id = m.conversation_id
         and cm.user_id = (select auth.uid())
    )
    and not exists (
      select 1
        from public.message_user_deletions d
       where d.message_id = m.id
         and d.user_id = (select auth.uid())
    )
  order by m.conversation_id, m.created_at desc, m.id desc;
$function$;

revoke all on function public.get_conversation_latest_messages(uuid[])
  from public, anon;
grant execute on function public.get_conversation_latest_messages(uuid[])
  to authenticated;

create or replace function public.get_unread_counts()
returns table (
  conversation_id uuid,
  unread_count bigint
)
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  select m.conversation_id, count(*)::bigint
    from public.messages m
    join public.conversation_members cm
      on cm.conversation_id = m.conversation_id
     and cm.user_id = (select auth.uid())
    left join public.message_reads mr
      on mr.message_id = m.id
     and mr.user_id = (select auth.uid())
   where (select auth.uid()) is not null
     and m.sender_id <> (select auth.uid())
     and m.deleted_at is null
     and mr.message_id is null
     and not exists (
       select 1
         from public.message_user_deletions d
        where d.message_id = m.id
          and d.user_id = (select auth.uid())
     )
   group by m.conversation_id;
$function$;

revoke all on function public.get_unread_counts() from public, anon;
grant execute on function public.get_unread_counts() to authenticated;

notify pgrst, 'reload schema';

commit;
