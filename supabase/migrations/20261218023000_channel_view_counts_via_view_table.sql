begin;

-- Keep view counters in the dedicated views table. Updating messages from a
-- trigger would collide with the existing message mutation authorization guard.
drop trigger if exists channel_message_view_count_increment on public.channel_message_views;
drop function if exists private.increment_channel_message_view_count();
alter table public.messages drop column if exists channel_view_count;

create or replace function public.get_channel_message_view_counts(
  p_conversation_id uuid,
  p_message_ids uuid[]
) returns table(message_id uuid, view_count bigint)
language plpgsql
stable
security definer
set search_path=''
as $$
declare v_role text;
begin
  if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  v_role:=public.conversation_actor_role(p_conversation_id,auth.uid());
  if v_role not in ('owner','admin') then
    raise exception using errcode='42501',message='channel_admin_only';
  end if;
  if not exists(select 1 from public.conversations where id=p_conversation_id and type='channel') then
    raise exception 'not_channel';
  end if;
  if coalesce(cardinality(p_message_ids),0)>100 then
    raise exception using errcode='22023',message='too_many_message_ids';
  end if;
  return query
    select requested.id,count(v.user_id)::bigint
    from unnest(coalesce(p_message_ids,'{}'::uuid[])) as requested(id)
    left join public.channel_message_views v
      on v.message_id=requested.id and v.conversation_id=p_conversation_id
    join public.messages m on m.id=requested.id and m.conversation_id=p_conversation_id
    group by requested.id;
end;
$$;

revoke all on function public.get_channel_message_view_counts(uuid,uuid[]) from public,anon;
grant execute on function public.get_channel_message_view_counts(uuid,uuid[]) to authenticated;

commit;
