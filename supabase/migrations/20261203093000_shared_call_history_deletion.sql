alter table public.call_sessions
  add column if not exists deleted_at timestamptz,
  add column if not exists deleted_by uuid references auth.users(id) on delete set null;

create index if not exists call_sessions_visible_conversation_idx
  on public.call_sessions (conversation_id, created_at)
  where deleted_at is null;

comment on column public.call_sessions.deleted_at is
  'When set, the call event is hidden from both participants chat history; a shared system notice remains in the conversation.';
comment on column public.call_sessions.deleted_by is
  'Participant who requested shared removal of this call-history event.';