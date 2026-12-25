alter table public.saved_messages
  add column if not exists conversation_id uuid references public.conversations(id) on delete set null,
  add column if not exists sender_id uuid references auth.users(id) on delete set null,
  add column if not exists source_created_at timestamptz,
  add column if not exists storage_path text,
  add column if not exists bucket_id text,
  add column if not exists file_name text,
  add column if not exists mime_type text,
  add column if not exists file_size bigint,
  add column if not exists duration_ms integer;

-- Backfill existing saved entries while the original message and its attachment
-- metadata are still available. No FK is added to source_message_id so saved
-- text/metadata remains available if the original message is later deleted.
update public.saved_messages s
set conversation_id = coalesce(s.conversation_id, m.conversation_id),
    sender_id = coalesce(s.sender_id, m.sender_id),
    source_created_at = coalesce(s.source_created_at, m.created_at),
    storage_path = coalesce(s.storage_path, a.storage_path),
    bucket_id = coalesce(s.bucket_id, a.bucket_id),
    file_name = coalesce(s.file_name, a.file_name),
    mime_type = coalesce(s.mime_type, a.mime_type),
    file_size = coalesce(s.file_size, a.file_size),
    duration_ms = coalesce(s.duration_ms, a.duration_ms)
from public.messages m
left join public.message_attachments a on a.message_id = m.id
where s.source_message_id = m.id;

create index if not exists saved_messages_user_created_idx
  on public.saved_messages (user_id, created_at desc);