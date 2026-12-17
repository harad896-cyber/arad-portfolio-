create or replace function public.delete_message_for_everyone(p_message_id uuid)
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
  from public.messages m where m.id = p_message_id for update;
  if not found then
    raise exception 'message not found' using errcode = 'P0002';
  end if;
  if v_deleted_at is not null then return true; end if;
  if v_sender_id <> v_uid then
    select c.type into v_type from public.conversations c where c.id = v_conversation_id;
    if v_type not in ('group', 'channel')
       or not private.has_conversation_permission(
         v_conversation_id, 'DELETE_ANY_MESSAGE'::public.conversation_permission_v2, v_uid
       ) then
      raise exception 'not allowed to delete this message' using errcode = '42501';
    end if;
  end if;
  update public.messages
  set body = 'این پیام حذف شد', message_type = 'system',
      edited_at = null, deleted_at = null, reply_to = null
  where id = p_message_id;

  -- Keep attachment rows until privileged Storage cleanup completes.
  -- This preserves retry information if object deletion temporarily fails.
  delete from public.message_reactions where message_id = p_message_id;
  delete from public.message_read_receipts where message_id = p_message_id;
  return true;
end;
$$;
revoke all on function public.delete_message_for_everyone(uuid) from public, anon;
grant execute on function public.delete_message_for_everyone(uuid) to authenticated;
