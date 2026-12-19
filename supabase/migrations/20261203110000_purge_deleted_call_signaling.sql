create or replace function public.delete_call_history_for_everyone(p_call_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_caller_id uuid;
  v_callee_id uuid;
begin
  if v_uid is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;

  select cs.caller_id, cs.callee_id
    into v_caller_id, v_callee_id
  from public.call_sessions cs
  where cs.id = p_call_id
  for update;

  if not found then
    raise exception 'call history not found' using errcode = 'P0002';
  end if;

  if v_uid <> v_caller_id and v_uid <> v_callee_id then
    raise exception 'not a call participant' using errcode = '42501';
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

revoke all on function public.delete_call_history_for_everyone(uuid) from public;
grant execute on function public.delete_call_history_for_everyone(uuid) to authenticated;