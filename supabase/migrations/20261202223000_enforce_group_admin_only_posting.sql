begin;

-- Keep channel publishing admin-only and also enforce the group's explicit
-- "only admins can post" switch. This trigger is the final authority even
-- when an old APK, stale permission cache, REST client, or forged request
-- attempts to insert a message directly.
create or replace function private.enforce_conversation_posting_rules()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_type text;
  v_only_admins_can_post boolean;
  v_role text;
  v_actor uuid := auth.uid();
begin
  -- Trusted backend jobs may create system messages without an end-user JWT.
  if current_setting('request.jwt.claim.role', true) = 'service_role' then
    return new;
  end if;

  if v_actor is null or new.sender_id is distinct from v_actor then
    raise exception using errcode = '42501', message = 'message_sender_mismatch';
  end if;

  select c.type, c.only_admins_can_post
    into v_type, v_only_admins_can_post
    from public.conversations c
   where c.id = new.conversation_id;

  if not found then
    raise exception using errcode = '42501', message = 'conversation_not_found';
  end if;

  if v_type in ('group', 'channel') then
    v_role := public.conversation_actor_role(new.conversation_id, v_actor);

    if v_type = 'channel'
       and coalesce(v_role, '') not in ('owner', 'admin') then
      raise exception using errcode = '42501', message = 'channel_admins_only';
    end if;

    if v_type = 'group'
       and coalesce(v_only_admins_can_post, false)
       and coalesce(v_role, '') not in ('owner', 'admin') then
      raise exception using errcode = '42501', message = 'group_admins_only';
    end if;
  end if;

  return new;
end;
$$;

drop trigger if exists messages_channel_admin_only on public.messages;
drop trigger if exists a_enforce_channel_admin_only on public.messages;
drop trigger if exists messages_group_admin_only on public.messages;
drop trigger if exists a_enforce_conversation_posting_rules on public.messages;

create trigger a_enforce_conversation_posting_rules
before insert on public.messages
for each row
execute function private.enforce_conversation_posting_rules();

revoke all on function private.enforce_conversation_posting_rules()
  from public, anon, authenticated;

commit;
