-- Serialize group Slow Mode inserts per sender to prevent concurrent bypass.
create table if not exists private.group_slow_mode_state (
 conversation_id uuid not null references public.conversations(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 last_sent_at timestamptz not null,
 next_allowed_at timestamptz not null,
 primary key (conversation_id,user_id)
);
alter table private.group_slow_mode_state enable row level security;
revoke all on private.group_slow_mode_state from public, anon, authenticated;

create or replace function private.enforce_group_slow_mode_before_insert()
returns trigger language plpgsql security definer set search_path = ''
as $function$
declare
 v_type text;
 v_role text;
 v_seconds integer := 0;
 v_last timestamptz;
 v_next timestamptz;
 v_now timestamptz := clock_timestamp();
 v_retry integer;
begin
 select c.type into v_type from public.conversations c where c.id = new.conversation_id;
 if v_type is distinct from 'group' then return new; end if;
 v_role := public.conversation_actor_role(new.conversation_id,new.sender_id);
 if v_role is null or v_role in ('owner','admin') then return new; end if;
 if v_role not in ('member','moderator') then
   raise exception using errcode = '42501', message = 'group_message_not_permitted';
 end if;
 select coalesce(s.slow_mode_seconds,0) into v_seconds
 from public.group_custom_settings s where s.conversation_id = new.conversation_id;
 if coalesce(v_seconds,0) <= 0 then return new; end if;
 select max(m.created_at) into v_last from public.messages m
 where m.conversation_id = new.conversation_id and m.sender_id = new.sender_id
 and m.deleted_at is null and m.message_type <> 'system';
 if v_last is not null and v_last + make_interval(secs => v_seconds) > v_now then
   v_retry := greatest(1, ceil(extract(epoch from (v_last + make_interval(secs => v_seconds) - v_now)))::integer);
   raise exception using errcode = '54000', message = 'slow_mode_active', detail = v_retry::text;
 end if;
 insert into private.group_slow_mode_state(conversation_id,user_id,last_sent_at,next_allowed_at)
 values(new.conversation_id,new.sender_id,v_now,v_now + make_interval(secs => v_seconds))
 on conflict(conversation_id,user_id) do update
 set last_sent_at = excluded.last_sent_at, next_allowed_at = excluded.next_allowed_at
 where private.group_slow_mode_state.next_allowed_at <= v_now
 returning next_allowed_at into v_next;
 if v_next is null then
   select state.next_allowed_at into v_next from private.group_slow_mode_state state
   where state.conversation_id = new.conversation_id and state.user_id = new.sender_id;
   v_retry := greatest(1, ceil(extract(epoch from (v_next - v_now)))::integer);
   raise exception using errcode = '54000', message = 'slow_mode_active', detail = v_retry::text;
 end if;
 return new;
end;
$function$;
drop trigger if exists enforce_group_slow_mode_before_insert on public.messages;
create trigger enforce_group_slow_mode_before_insert before insert on public.messages
for each row execute function private.enforce_group_slow_mode_before_insert();
