-- Persist WebRTC offer, answer, and ICE signaling so late subscribers
-- can recover the negotiation after temporary Realtime disconnects.
create table if not exists public.call_signals (
  id uuid primary key default gen_random_uuid(),
  session_id uuid not null references public.call_sessions(id) on delete cascade,
  sender_id uuid not null references auth.users(id) on delete cascade,
  kind text not null check (kind in ('offer', 'answer', 'ice', 'hangup', 'renegotiate')),
  payload jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

alter table public.call_signals enable row level security;
grant select, insert on public.call_signals to authenticated;

drop policy if exists call_signals_insert_participant on public.call_signals;
create policy call_signals_insert_participant
on public.call_signals
for insert to authenticated
with check (
  sender_id = (select auth.uid())
  and exists (
    select 1
      from public.call_sessions cs
     where cs.id = call_signals.session_id
       and (cs.caller_id = (select auth.uid()) or cs.callee_id = (select auth.uid()))
  )
);

drop policy if exists call_signals_select_participant on public.call_signals;
create policy call_signals_select_participant
on public.call_signals
for select to authenticated
using (
  exists (
    select 1
      from public.call_sessions cs
     where cs.id = call_signals.session_id
       and (cs.caller_id = (select auth.uid()) or cs.callee_id = (select auth.uid()))
  )
);

create index if not exists call_signals_session_created_idx
  on public.call_signals(session_id, created_at);
create index if not exists idx_call_signals_sender_id_98b12d
  on public.call_signals(sender_id);

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
     where pubname = 'supabase_realtime'
       and schemaname = 'public'
       and tablename = 'call_signals'
  ) then
    alter publication supabase_realtime add table public.call_signals;
  end if;
end
$$;
