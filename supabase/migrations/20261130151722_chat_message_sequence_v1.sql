-- Stage 1: additive, backwards-compatible message identity and ordering.
-- client_message_id already exists and is used by the Flutter offline outbox.
-- Keep its name and nullable behavior so legacy rows and older clients remain valid.

create sequence if not exists public.messages_seq_seq as bigint;

alter table public.messages
  add column if not exists seq bigint;

-- Backfill deterministic order for all existing rows before enabling the default.
-- The global sequence is strictly increasing; within each conversation it preserves
-- the established (created_at, id) order. Gaps are expected and harmless.
with ordered_messages as (
  select
    id,
    row_number() over (
      order by conversation_id, created_at, id
    )::bigint as assigned_seq
  from public.messages
  where seq is null
)
update public.messages as m
   set seq = ordered_messages.assigned_seq
  from ordered_messages
 where m.id = ordered_messages.id;

select setval(
  'public.messages_seq_seq',
  coalesce((select max(seq) from public.messages), 0) + 1,
  false
);

alter table public.messages
  alter column seq set default nextval('public.messages_seq_seq'),
  alter column seq set not null;

alter sequence public.messages_seq_seq
  owned by public.messages.seq;

create unique index if not exists messages_seq_uidx
  on public.messages (seq);

create index if not exists messages_conversation_seq_idx
  on public.messages (conversation_id, seq desc);

comment on column public.messages.seq is
  'Server-assigned monotonic message ordering key; globally unique, ordered within each conversation. Gaps are valid.';

comment on column public.messages.client_message_id is
  'Client-generated UUID for idempotent offline retries. Nullable for legacy messages; unique when present.';
