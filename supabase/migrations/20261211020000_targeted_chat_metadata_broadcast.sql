-- Route message metadata changes through private, conversation-scoped Broadcast topics.
-- The three metadata tables intentionally keep message_id as their relation to messages;
-- conversation_id is derived at trigger time so no duplicated mutable ownership column is needed.

create or replace function public.broadcast_chat_message_metadata_change()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, realtime
as $$
declare
  v_message_id uuid;
  v_conversation_id uuid;
  v_topic text;
begin
  if tg_op = 'DELETE' then
    v_message_id := old.message_id;
  else
    v_message_id := new.message_id;
  end if;

  select m.conversation_id
    into v_conversation_id
    from public.messages as m
   where m.id = v_message_id;

  -- A message may already have been deleted when its FK cascade removes metadata.
  -- There is no active conversation screen that needs a metadata refresh then.
  if v_conversation_id is null then
    if tg_op = 'DELETE' then return old; else return new; end if;
  end if;

  v_topic := 'conversation:' || v_conversation_id::text || ':message-metadata';

  perform realtime.send(
    jsonb_build_object(
      'table_name', tg_table_name,
      'operation', tg_op,
      'message_id', v_message_id
    ),
    'message_metadata',
    v_topic,
    true
  );

  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;

revoke all on function public.broadcast_chat_message_metadata_change() from public, anon, authenticated;

drop trigger if exists message_reactions_metadata_broadcast on public.message_reactions;
create trigger message_reactions_metadata_broadcast
after insert or update or delete on public.message_reactions
for each row execute function public.broadcast_chat_message_metadata_change();

drop trigger if exists message_read_receipts_metadata_broadcast on public.message_read_receipts;
create trigger message_read_receipts_metadata_broadcast
after insert or update or delete on public.message_read_receipts
for each row execute function public.broadcast_chat_message_metadata_change();

drop trigger if exists message_attachments_metadata_broadcast on public.message_attachments;
create trigger message_attachments_metadata_broadcast
after insert or update or delete on public.message_attachments
for each row execute function public.broadcast_chat_message_metadata_change();

-- Private topic authorization: only members of the addressed conversation can subscribe.
drop policy if exists gapresan_conversation_metadata_broadcast_read on realtime.messages;
create policy gapresan_conversation_metadata_broadcast_read
on realtime.messages
for select
to authenticated
using (
  extension = 'broadcast'
  and exists (
    select 1
      from public.conversation_members as cm
     where cm.user_id = (select auth.uid())
       and cm.conversation_id::text = split_part(realtime.topic(), ':', 2)
  )
);

grant select on realtime.messages to authenticated;

comment on function public.broadcast_chat_message_metadata_change() is
  'Broadcasts compact metadata-change notices only to the private topic of the message conversation.';
