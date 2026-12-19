begin;

alter table public.messages
  add column if not exists channel_view_count bigint not null default 0;

create or replace function private.increment_channel_message_view_count()
returns trigger
language plpgsql
security definer
set search_path=''
as $$
begin
  update public.messages
  set channel_view_count=channel_view_count+1
  where id=new.message_id
    and conversation_id=new.conversation_id;
  return new;
end;
$$;

drop trigger if exists channel_message_view_count_increment on public.channel_message_views;
create trigger channel_message_view_count_increment
after insert on public.channel_message_views
for each row execute function private.increment_channel_message_view_count();

create or replace function public.record_channel_recent_views(
  p_conversation_id uuid,
  p_message_ids uuid[]
) returns integer
language plpgsql
security definer
set search_path=''
as $$
declare v_inserted integer;
begin
  if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  if not exists(select 1 from public.conversations c
    where c.id=p_conversation_id and c.type='channel') then
    raise exception 'not_channel';
  end if;
  if public.conversation_actor_role(p_conversation_id,auth.uid()) is null then
    raise exception using errcode='42501',message='channel_membership_required';
  end if;
  if coalesce(cardinality(p_message_ids),0)>50 then
    raise exception using errcode='22023',message='too_many_viewed_messages';
  end if;
  insert into public.channel_message_views(message_id,conversation_id,user_id)
  select m.id,p_conversation_id,auth.uid()
  from public.messages m
  where m.conversation_id=p_conversation_id
    and m.id=any(coalesce(p_message_ids,'{}'::uuid[]))
    and m.deleted_at is null
  on conflict(message_id,user_id) do nothing;
  get diagnostics v_inserted=row_count;
  return v_inserted;
end;
$$;

revoke all on function public.record_channel_recent_views(uuid,uuid[]) from public,anon;
grant execute on function public.record_channel_recent_views(uuid,uuid[]) to authenticated;

commit;
