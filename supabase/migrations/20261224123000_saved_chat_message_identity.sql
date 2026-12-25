-- Keep each original message idempotently linked to its copy in the
-- owner's private Saved Messages conversation. A source can be saved by
-- multiple accounts because uniqueness is scoped to the saved conversation.
alter table public.messages
  add column if not exists saved_source_message_id uuid;

create unique index if not exists messages_saved_source_message_uidx
  on public.messages (conversation_id, saved_source_message_id)
  where saved_source_message_id is not null;
