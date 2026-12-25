create or replace function public.get_conversation_message_page(
  p_conversation_id uuid,
  p_limit integer default 30,
  p_use_sequence boolean default true
)
returns setof public.messages
language plpgsql
stable
security invoker
set search_path = ''
as $function$
declare
  v_limit integer := least(greatest(coalesce(p_limit, 30), 1), 50);
begin
  if coalesce(p_use_sequence, true) then
    return query
      select m.*
      from public.messages m
      where m.conversation_id = p_conversation_id
        and m.deleted_at is null
        and not exists (
          select 1
          from public.message_user_deletions d
          where d.message_id = m.id
            and d.user_id = (select auth.uid())
        )
      order by m.seq desc, m.id desc
      limit v_limit;
  else
    return query
      select m.*
      from public.messages m
      where m.conversation_id = p_conversation_id
        and m.deleted_at is null
        and not exists (
          select 1
          from public.message_user_deletions d
          where d.message_id = m.id
            and d.user_id = (select auth.uid())
        )
      order by m.created_at desc, m.id desc
      limit v_limit;
  end if;
end;
$function$;

revoke all on function public.get_conversation_message_page(uuid, integer, boolean)
  from public, anon;
grant execute on function public.get_conversation_message_page(uuid, integer, boolean)
  to authenticated;

notify pgrst, 'reload schema';
