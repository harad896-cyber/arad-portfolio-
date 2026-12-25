-- Permit the authenticated recipient to advance only the delivery timestamp
-- on a direct message. All message content and identity remain immutable to them.
create or replace function private.enforce_message_update_delete_permission()
returns trigger
language plpgsql
security definer
set search_path = 'pg_catalog', 'public', 'private'
as $function$
begin
  if tg_op = 'DELETE' then
    if old.sender_id <> auth.uid()
       and not private.has_conversation_permission(
         old.conversation_id,
         'DELETE_ANY_MESSAGE'::public.conversation_permission_v2,
         auth.uid()
       ) then
      raise exception using errcode = '42501', message = 'delete_any_message_not_permitted';
    end if;

    if old.sender_id <> auth.uid() then
      insert into public.group_audit_logs(
        conversation_id, actor_id, action, target_user_id, details
      ) values (
        old.conversation_id, auth.uid(), 'message_deleted', old.sender_id,
        jsonb_build_object('message_id', old.id)
      );
      insert into public.conversation_security_audit(
        conversation_id, actor_id, action, target_user_id, details
      ) values (
        old.conversation_id, auth.uid(), 'message_deleted', old.sender_id,
        jsonb_build_object('message_id', old.id)
      );
    end if;
    return old;
  end if;

  if new.sender_id is distinct from old.sender_id
     or new.conversation_id is distinct from old.conversation_id then
    raise exception using errcode = '42501', message = 'message_identity_immutable';
  end if;

  if old.sender_id <> auth.uid() then
    -- This transaction-local flag is set only inside the protected delivery RPC.
    -- The recipient may change delivered_at once, and nothing else.
    if coalesce(current_setting('app.allow_delivery_receipt_update', true), '') = 'on'
       and old.delivered_at is null
       and new.delivered_at is not null
       and (to_jsonb(new) - 'delivered_at') is not distinct from
           (to_jsonb(old) - 'delivered_at')
       and exists (
         select 1
         from public.conversations c
         join public.conversation_members cm
           on cm.conversation_id = c.id
         where c.id = old.conversation_id
           and c.type = 'direct'
           and cm.user_id = auth.uid()
       ) then
      return new;
    end if;

    if not private.has_conversation_permission(
      old.conversation_id,
      'DELETE_ANY_MESSAGE'::public.conversation_permission_v2,
      auth.uid()
    ) then
      raise exception using errcode = '42501', message = 'edit_any_message_not_permitted';
    end if;
  end if;

  return new;
end;
$function$;

create or replace function public.mark_conversation_messages_delivered(
  p_conversation_id uuid,
  p_message_ids uuid[] default null
)
returns integer
language plpgsql
security definer
set search_path = 'pg_catalog', 'public'
as $function$
declare
  v_uid uuid := auth.uid();
  v_updated integer := 0;
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  if not exists (
    select 1
    from public.conversation_members cm
    where cm.conversation_id = p_conversation_id
      and cm.user_id = v_uid
  ) then
    raise exception 'not_conversation_member' using errcode = '42501';
  end if;

  -- Group delivery is represented by per-recipient receipts, not delivered_at.
  if not exists (
    select 1
    from public.conversations c
    where c.id = p_conversation_id
      and c.type = 'direct'
  ) then
    return 0;
  end if;

  perform pg_catalog.set_config('app.allow_delivery_receipt_update', 'on', true);

  update public.messages m
     set delivered_at = now()
   where m.conversation_id = p_conversation_id
     and m.sender_id <> v_uid
     and m.deleted_at is null
     and m.delivered_at is null
     and (p_message_ids is null or m.id = any(p_message_ids));

  get diagnostics v_updated = row_count;
  perform pg_catalog.set_config('app.allow_delivery_receipt_update', 'off', true);
  return v_updated;
end;
$function$;

notify pgrst, 'reload schema';
