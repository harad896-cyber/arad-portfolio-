-- Stable, server-assigned ordering for messages.
-- Additive migration: preserves every existing message and the existing
-- client_message_id idempotency contract. This migration is committed to the
-- repository only; it is not automatically applied to a production database.

create table if not exists public.conversation_message_sequences (
  conversation_id uuid primary key,
  last_seq bigint not null default 0 check (last_seq >= 0)
);

alter table public.conversation_message_sequences enable row level security;
revoke all on table public.conversation_message_sequences from public, anon, authenticated;

alter table public.messages
  add column if not exists seq bigint;

-- Prevent concurrent inserts from racing the historical backfill and counter seed.
lock table public.messages in share row exclusive mode;

with ranked as (
  select
    id,
    row_number() over (
      partition by conversation_id
      order by created_at asc nulls first, id asc
    )::bigint as assigned_seq
  from public.messages
  where seq is null
)
update public.messages as message
set seq = ranked.assigned_seq
from ranked
where message.id = ranked.id;

insert into public.conversation_message_sequences (conversation_id, last_seq)
select conversation_id, max(seq)
from public.messages
where conversation_id is not null
group by conversation_id
on conflict (conversation_id) do update
set last_seq = greatest(
  public.conversation_message_sequences.last_seq,
  excluded.last_seq
);

create or replace function public.assign_conversation_message_seq()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if new.conversation_id is null then
    raise exception 'messages.conversation_id cannot be null when assigning seq';
  end if;

  -- Never trust a client-provided sequence number. Allocate atomically per chat.
  insert into public.conversation_message_sequences (conversation_id, last_seq)
  values (new.conversation_id, 1)
  on conflict (conversation_id) do update
    set last_seq = public.conversation_message_sequences.last_seq + 1
  returning last_seq into new.seq;

  return new;
end;
$$;

revoke all on function public.assign_conversation_message_seq() from public, anon, authenticated;

drop trigger if exists messages_assign_conversation_seq on public.messages;
create trigger messages_assign_conversation_seq
before insert on public.messages
for each row
execute function public.assign_conversation_message_seq();

alter table public.messages
  alter column seq set not null;

create unique index if not exists messages_conversation_seq_uidx
  on public.messages (conversation_id, seq);

comment on column public.messages.seq is
  'Server-assigned monotonic ordering number, unique within each conversation.';

comment on table public.conversation_message_sequences is
  'Private per-conversation sequence counters used by the messages insert trigger.';
