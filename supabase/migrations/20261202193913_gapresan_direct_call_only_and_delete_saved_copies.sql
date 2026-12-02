-- GapResan: one-to-one call history only, shared call removal, and
-- cleanup of saved copies when a message is deleted for everyone.
--
-- Existing group/channel call rows are hidden from the client API but are not
-- hard-deleted here. A separate explicit cleanup can remove historical rows
-- after the owner confirms that irreversible deletion.

-- PostgreSQL policies are permissive by default (OR). Drop the legacy
-- friendship policy as well as the broad member policy, otherwise the older
-- policy would still permit group/channel call inserts.
drop policy if exists direct_calls_require_friendship on public.call_sessions;
drop policy if exists call_sessions_insert_member on public.call_sessions;
create policy call_sessions_insert_member
on public.call_sessions
for insert to authenticated
with check (
  caller_id = (select auth.uid())
  and exists (
    select 1
    from public.conversations c
    join public.conversation_members caller_member
      on caller_member.conversation_id = c.id
     and caller_member.user_id = (select auth.uid())
    join public.conversation_members callee_member
      on callee_member.conversation_id = c.id
     and callee_member.user_id = call_sessions.callee_id
    where c.id = call_sessions.conversation_id
      and c.type = 'direct'
  )
);

-- Hide any legacy group/channel call records from the Data API as well.
drop policy if exists call_sessions_select_member on public.call_sessions;
create policy call_sessions_select_member
on public.call_sessions
for select to authenticated
using (
  (caller_id = (select auth.uid()) or callee_id = (select auth.uid()))
  and exists (
    select 1 from public.conversations c
    where c.id = call_sessions.conversation_id and c.type = 'direct'
  )
);

-- Keep privileged implementation functions in the non-exposed private schema.
-- Public RPCs are invoker wrappers and cannot be called by anon.
create or replace function private.delete_call_history_for_everyone(p_call_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_conversation_id uuid;
  v_caller_id uuid;
  v_callee_id uuid;
begin
  if v_uid is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;

  select cs.conversation_id, cs.caller_id, cs.callee_id
    into v_conversation_id, v_caller_id, v_callee_id
  from public.call_sessions cs
  where cs.id = p_call_id
  for update;

  if not found then
    raise exception 'call history not found' using errcode = 'P0002';
  end if;

  if v_uid <> v_caller_id and v_uid <> v_callee_id then
    raise exception 'not a call participant' using errcode = '42501';
  end if;

  if not exists (
    select 1 from public.conversations c
    where c.id = v_conversation_id and c.type = 'direct'
  ) then
    raise exception 'call history is only available in direct conversations'
      using errcode = '42501';
  end if;

  update public.call_sessions
  set deleted_at = coalesce(deleted_at, now()),
      deleted_by = coalesce(deleted_by, v_uid),
      offer_sdp = null,
      answer_sdp = null
  where id = p_call_id;

  delete from public.call_signals where session_id = p_call_id;
  return true;
end;
$$;

revoke all on function private.delete_call_history_for_everyone(uuid) from public, anon;
grant execute on function private.delete_call_history_for_everyone(uuid) to authenticated;

create or replace function public.delete_call_history_for_everyone(p_call_id uuid)
returns boolean
language sql
security invoker
set search_path = ''
as $$
  select private.delete_call_history_for_everyone(p_call_id);
$$;

revoke all on function public.delete_call_history_for_everyone(uuid) from public, anon;
grant execute on function public.delete_call_history_for_everyone(uuid) to authenticated;

create or replace function private.delete_message_for_everyone(p_message_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_conversation_id uuid;
  v_sender_id uuid;
  v_deleted_at timestamptz;
  v_type text;
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;

  select m.conversation_id, m.sender_id, m.deleted_at
    into v_conversation_id, v_sender_id, v_deleted_at
  from public.messages m
  where m.id = p_message_id
  for update;

  if not found then
    raise exception 'message not found' using errcode = 'P0002';
  end if;
  if v_deleted_at is not null then
    return true;
  end if;

  if v_sender_id <> v_uid then
    select c.type into v_type
    from public.conversations c
    where c.id = v_conversation_id;

    if v_type not in ('group', 'channel')
       or not private.has_conversation_permission(
         v_conversation_id,
         'DELETE_ANY_MESSAGE'::public.conversation_permission_v2,
         v_uid
       ) then
      raise exception 'not allowed to delete this message' using errcode = '42501';
    end if;
  end if;

  update public.messages
  set body = 'این پیام حذف شد',
      message_type = 'system',
      edited_at = null,
      deleted_at = null,
      reply_to = null
  where id = p_message_id;

  -- Remove saved copies for every member; the shared tombstone remains in chat.
  delete from public.saved_messages
  where source_message_id = p_message_id;

  delete from public.message_attachments where message_id = p_message_id;
  delete from public.message_reactions where message_id = p_message_id;
  delete from public.message_read_receipts where message_id = p_message_id;
  return true;
end;
$$;

revoke all on function private.delete_message_for_everyone(uuid) from public, anon;
grant execute on function private.delete_message_for_everyone(uuid) to authenticated;

create or replace function public.delete_message_for_everyone(p_message_id uuid)
returns boolean
language sql
security invoker
set search_path = ''
as $$
  select private.delete_message_for_everyone(p_message_id);
$$;

revoke all on function public.delete_message_for_everyone(uuid) from public, anon;
grant execute on function public.delete_message_for_everyone(uuid) to authenticated;
