create or replace function public.mark_conversation_messages_delivered(
  p_conversation_id uuid,
  p_message_ids uuid[] default null
)
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_uid uuid := auth.uid();
  v_updated integer := 0;
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  if not exists (
    select 1
    from public.conversation_members cm
    where cm.conversation_id = p_conversation_id
      and cm.user_id = v_uid
  ) then
    raise exception 'not_conversation_member' using errcode = '42501';
  end if;

  -- A single delivered_at timestamp is meaningful only for one-to-one chats.
  -- Group delivery needs per-recipient receipts and is deliberately not inferred.
  if not exists (
    select 1
    from public.conversations c
    where c.id = p_conversation_id
      and c.type = 'direct'
  ) then
    return 0;
  end if;

  update public.messages m
     set delivered_at = now()
   where m.conversation_id = p_conversation_id
     and m.sender_id <> v_uid
     and m.deleted_at is null
     and m.delivered_at is null
     and (p_message_ids is null or m.id = any(p_message_ids));

  get diagnostics v_updated = row_count;
  return v_updated;
end;
$function$;

revoke all on function public.mark_conversation_messages_delivered(uuid, uuid[]) from public, anon;
grant execute on function public.mark_conversation_messages_delivered(uuid, uuid[]) to authenticated;