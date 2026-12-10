begin;

-- Direct messaging no longer requires a friend request. The RPC still validates
-- authentication, peer existence, and bilateral blocking, and creates the
-- two-member conversation atomically.
create or replace function public.create_direct_conversation(p_peer_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_cid uuid;
begin
  if v_uid is null then
    raise exception using errcode='42501', message='not_authenticated';
  end if;
  if p_peer_id is null or p_peer_id = v_uid then
    raise exception using errcode='22023', message='invalid_peer';
  end if;
  if not exists (select 1 from auth.users u where u.id=p_peer_id) then
    raise exception using errcode='P0002', message='user_not_found';
  end if;

  if exists (
    select 1 from public.user_blocks b
    where (b.blocker_id=v_uid and b.blocked_id=p_peer_id)
       or (b.blocker_id=p_peer_id and b.blocked_id=v_uid)
  ) then
    raise exception using errcode='42501', message='interaction_blocked';
  end if;

  select c.id into v_cid
  from public.conversations c
  where c.type='direct'
    and exists (select 1 from public.conversation_members a where a.conversation_id=c.id and a.user_id=v_uid)
    and exists (select 1 from public.conversation_members b where b.conversation_id=c.id and b.user_id=p_peer_id)
    and (select count(*) from public.conversation_members m where m.conversation_id=c.id)=2
  order by c.created_at desc
  limit 1;

  if v_cid is not null then
    return v_cid;
  end if;

  insert into public.conversations(type,created_by)
  values ('direct',v_uid)
  returning id into v_cid;

  insert into public.conversation_members(conversation_id,user_id,role)
  values (v_cid,v_uid,'member'),(v_cid,p_peer_id,'member');

  return v_cid;
end;
$function$;

revoke all on function public.create_direct_conversation(uuid) from public, anon;
grant execute on function public.create_direct_conversation(uuid) to authenticated;

-- Daily quota: at most five distinct NEW direct-chat recipients per UTC day.
-- Existing conversations and recipients who have already messaged the user
-- are not charged again. The transaction advisory lock closes concurrent-send
-- races so two simultaneous first messages cannot exceed the quota.
create or replace function private.enforce_daily_new_direct_recipient_limit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_type text;
  v_peer uuid;
  v_day_start timestamptz := date_trunc('day', now() at time zone 'UTC') at time zone 'UTC';
  v_new_recipients integer;
begin
  if current_setting('request.jwt.claim.role',true)='service_role' then
    return new;
  end if;

  if v_uid is null or new.sender_id is distinct from v_uid then
    raise exception using errcode='42501', message='not_authorized';
  end if;

  select c.type into v_type
  from public.conversations c
  where c.id=new.conversation_id;

  if v_type <> 'direct' then
    return new;
  end if;

  select cm.user_id into v_peer
  from public.conversation_members cm
  where cm.conversation_id=new.conversation_id
    and cm.user_id<>v_uid
  limit 1;

  if v_peer is null then
    raise exception using errcode='42501', message='direct_recipient_missing';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(v_uid::text, 518274));

  -- A recipient is "new" only when this sender's first-ever conversation
  -- message to that peer is being sent today. A peer who wrote first is
  -- already an established conversation and does not consume quota.
  select count(distinct peer_user_id)::integer into v_new_recipients
  from (
    select c.id, peer.user_id as peer_user_id
    from public.conversations c
    join public.conversation_members mine
      on mine.conversation_id=c.id and mine.user_id=v_uid
    join public.conversation_members peer
      on peer.conversation_id=c.id and peer.user_id<>v_uid
    join public.messages m on m.conversation_id=c.id
    where c.type='direct'
    group by c.id, peer.user_id
    having min(m.created_at)>=v_day_start
       and (array_agg(m.sender_id order by m.created_at,m.id))[1]=v_uid
  ) first_chats;

  if not exists (
    select 1 from public.messages prior
    where prior.conversation_id=new.conversation_id
  ) and v_new_recipients >= 5 then
    raise exception using errcode='P0001',
      message='daily_new_message_recipient_limit',
      detail='Daily limit is five new direct-message recipients.';
  end if;

  return new;
end;
$function$;

revoke all on function private.enforce_daily_new_direct_recipient_limit() from public, anon, authenticated;
drop trigger if exists a_enforce_daily_new_direct_recipient_limit on public.messages;
create trigger a_enforce_daily_new_direct_recipient_limit
before insert on public.messages
for each row execute function private.enforce_daily_new_direct_recipient_limit();

-- Replace the historical friend-request gate with membership + type-aware
-- authorization. Group/channel permission checks remain exactly as before.
drop policy if exists messages_insert_member on public.messages;
create policy messages_insert_member
on public.messages
for insert to authenticated
with check (
  sender_id=(select auth.uid())
  and exists (
    select 1 from public.conversation_members cm
    where cm.conversation_id=messages.conversation_id
      and cm.user_id=(select auth.uid())
  )
  and exists (
    select 1
    from public.conversations c
    where c.id=messages.conversation_id
      and (
        (c.type='direct' and
          (select count(*) from public.conversation_members dm
           where dm.conversation_id=c.id)=2)
        or
        (c.type in ('group','channel') and
          private.can_send_conversation_message(
            c.id,(select auth.uid()),messages.message_type
          ))
      )
  )
);

commit;
