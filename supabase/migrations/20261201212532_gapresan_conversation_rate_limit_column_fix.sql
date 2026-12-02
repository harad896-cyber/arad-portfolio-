create or replace function private.consume_conversation_rate_limit(
  p_conversation_id uuid,
  p_action text,
  p_limit integer,
  p_window_seconds integer
) returns void
language plpgsql
security definer
set search_path = public, private
as $function$
declare
  v_count integer;
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception using errcode='42501',message='not_authenticated';
  end if;
  if p_limit < 1 or p_window_seconds < 1 then
    raise exception 'invalid_rate_limit';
  end if;
  insert into public.conversation_action_limits(actor_id,conversation_id,action,window_started_at,use_count)
  values(v_uid,p_conversation_id,p_action,now(),1)
  on conflict(actor_id,conversation_id,action) do update set
    window_started_at = case
      when public.conversation_action_limits.window_started_at <= now() - make_interval(secs=>p_window_seconds)
      then now() else public.conversation_action_limits.window_started_at end,
    use_count = case
      when public.conversation_action_limits.window_started_at <= now() - make_interval(secs=>p_window_seconds)
      then 1 else public.conversation_action_limits.use_count + 1 end
  returning use_count into v_count;
  if v_count > p_limit then
    raise exception using errcode='42901',message='rate_limit_exceeded';
  end if;
end;
$function$;
