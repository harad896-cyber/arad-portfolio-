-- Stable client-generated IDs make offline text retries idempotent.
-- NULL remains valid for all legacy messages and for message types that do not
-- yet participate in the offline text outbox.
alter table public.messages
  add column if not exists client_message_id uuid;

create unique index if not exists messages_client_message_id_uidx
  on public.messages (client_message_id);
