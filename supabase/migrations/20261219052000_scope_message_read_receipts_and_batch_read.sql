begin;

alter table public.message_read_receipts
  add column if not exists conversation_id uuid;

update public.message_read_receipts r
   set conversation_id = m.conversation_id
  from public.messages m
 where m.id = r.message_id
   and r.conversation_id is distinct from m.conversation_id;

do $$
begin
  if exists (select 1 from public.message_read_receipts where conversation_id is null) then
    raise exception 'message_read_receipts contains orphan rows; refusing to enforce conversation_id';
  end if;
end $$;

alter table public.message_read_receipts
  alter column conversation_id set not null;

do $$
begin
  if not exists (
    select 1 from pg_constraint
     where conname = 'message_read_receipts_conversation_id_fkey'
       and conrelid = 'public.message_read_receipts'::regclass
  ) then
    alter table public.message_read_receipts
      add constraint message_read_receipts_conversation_id_fkey
      foreign key (conversation_id) references public.conversations(id) on delete cascade;
  end if;
end $$;

create index if not exists idx_message_read_receipts_conversation_id
  on public.message_read_receipts(conversation_id, message_id);

create or replace function public.set_message_read_receipt_conversation_id()
returns trigger
language plpgsql
set search_path = pg_catalog, public
as $$
declare
  v_conversation_id uuid;
begin
  select m.conversation_id into v_conversation_id
    from public.messages m
   where m.id = new.message_id;

  if v_conversation_id is null then
    raise exception 'message_not_found' using errcode = '23503';
  end if;

  if new.conversation_id is not null and new.conversation_id <> v_conversation_id then
    raise exception 'receipt_conversation_mismatch' using errcode = '23514';
  end if;

  new.conversation_id := v_conversation_id;
  return new;
end;
$$;

drop trigger if exists set_message_read_receipt_conversation_id
  on public.message_read_receipts;
create trigger set_message_read_receipt_conversation_id
before insert or update of message_id, conversation_id
on public.message_read_receipts
for each row execute function public.set_message_read_receipt_conversation_id();

drop policy if exists message_read_receipts_insert_self on public.message_read_receipts;
create policy message_read_receipts_insert_self
on public.message_read_receipts
for insert to authenticated
with check (
  reader_id = (select auth.uid())
  and exists (
    select 1
      from public.messages m
      join public.conversation_members cm
        on cm.conversation_id = m.conversation_id
       and cm.user_id = (select auth.uid())
     where m.id = message_read_receipts.message_id
       and m.conversation_id = message_read_receipts.conversation_id
       and m.sender_id <> (select auth.uid())
       and m.deleted_at is null
  )
);

drop policy if exists message_read_receipts_select_related on public.message_read_receipts;
create policy message_read_receipts_select_related
on public.message_read_receipts
for select to authenticated
using (
  exists (
    select 1
      from public.conversation_members cm
     where cm.conversation_id = message_read_receipts.conversation_id
       and cm.user_id = (select auth.uid())
  )
);

drop function if exists public.mark_messages_read(uuid);
create function public.mark_messages_read(
  p_conversation_id uuid,
  p_message_ids uuid[] default null
)
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_uid uuid := auth.uid();
  v_affected integer;
begin
  if v_uid is null then
    raise exception 'Authentication required' using errcode = '28000';
  end if;

  if not exists (
    select 1 from public.conversation_members cm
     where cm.conversation_id = p_conversation_id
       and cm.user_id = v_uid
  ) then
    raise exception 'Conversation membership required' using errcode = '42501';
  end if;

  insert into public.message_read_receipts
    (message_id, reader_id, read_at)
  select m.id, v_uid, now()
    from public.messages m
   where m.conversation_id = p_conversation_id
     and m.sender_id <> v_uid
     and m.deleted_at is null
     and (p_message_ids is null or m.id = any(p_message_ids))
  on conflict (message_id, reader_id) do nothing;

  get diagnostics v_affected = row_count;
  return v_affected;
end;
$$;

revoke all on function public.mark_messages_read(uuid, uuid[]) from public, anon;
grant execute on function public.mark_messages_read(uuid, uuid[]) to authenticated;

commit;