-- Join a public group/channel by its immutable conversation id after the user
-- explicitly taps the join/subscribe button in the in-app preview.
create or replace function public.join_public_conversation_by_id(
  p_conversation_id uuid
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_type text;
  v_username text;
  v_needs_approval boolean;
  v_affected integer := 0;
begin
  if v_uid is null then
    raise exception using errcode = '42501', message = 'not_authenticated';
  end if;
  if p_conversation_id is null then
    raise exception 'conversation_not_found';
  end if;

  select c.type, c.username, coalesce(c.join_approval, false)
    into v_type, v_username, v_needs_approval
  from public.conversations c
  where c.id = p_conversation_id
    and c.is_public = true
    and c.type in ('group', 'channel');

  if v_type is null then
    raise exception 'public_conversation_not_found';
  end if;

  if exists (
    select 1 from public.conversation_members m
    where m.conversation_id = p_conversation_id and m.user_id = v_uid
  ) then
    return jsonb_build_object(
      'status', 'already_member',
      'conversation_id', p_conversation_id,
      'type', v_type
    );
  end if;

  if exists (
    select 1 from public.group_banned_members b
    where b.conversation_id = p_conversation_id and b.user_id = v_uid
  ) then
    raise exception using errcode = '42501', message = 'banned';
  end if;

  perform private.consume_conversation_rate_limit(
    p_conversation_id, 'join_public', 10, 60
  );

  if v_needs_approval then
    if v_type = 'channel' then
      insert into public.conversation_join_requests(
        conversation_id, user_id, status
      )
      values (p_conversation_id, v_uid, 'pending')
      on conflict (conversation_id, user_id) do update
        set status = 'pending',
            invite_link_id = null,
            created_at = now(),
            reviewed_by = null,
            reviewed_at = null;

      insert into public.conversation_security_audit(
        conversation_id, actor_id, action, target_user_id, details
      )
      values (
        p_conversation_id, v_uid, 'channel_join_requested_by_username',
        v_uid, jsonb_build_object('source', 'public_id', 'username', v_username)
      );
    else
      insert into public.group_join_requests(
        conversation_id, user_id, invite_id
      )
      values (p_conversation_id, v_uid, null)
      on conflict (conversation_id, user_id, status) do nothing;

      get diagnostics v_affected = row_count;
      if v_affected > 0 then
        insert into public.group_audit_logs(
          conversation_id, actor_id, action, target_user_id, details
        )
        values (
          p_conversation_id, v_uid, 'join_requested_by_public_username',
          v_uid, jsonb_build_object('source', 'public_id', 'username', v_username)
        );

        insert into public.conversation_security_audit(
          conversation_id, actor_id, action, target_user_id, details
        )
        values (
          p_conversation_id, v_uid, 'group_join_requested_by_username',
          v_uid, jsonb_build_object('source', 'public_id', 'username', v_username)
        );
      end if;
    end if;

    return jsonb_build_object(
      'status', 'pending_approval',
      'conversation_id', p_conversation_id,
      'type', v_type
    );
  end if;

  insert into public.conversation_members(conversation_id, user_id, role)
  values (
    p_conversation_id,
    v_uid,
    case when v_type = 'channel' then 'subscriber' else 'member' end
  )
  on conflict (conversation_id, user_id) do nothing;
  get diagnostics v_affected = row_count;

  if v_affected > 0 then
    insert into public.group_audit_logs(
      conversation_id, actor_id, action, target_user_id, details
    )
    values (
      p_conversation_id, v_uid, 'joined_by_public_username',
      v_uid, jsonb_build_object('source', 'public_id', 'username', v_username, 'type', v_type)
    );

    insert into public.conversation_security_audit(
      conversation_id, actor_id, action, target_user_id, details
    )
    values (
      p_conversation_id, v_uid, 'joined_by_public_username',
      v_uid, jsonb_build_object('source', 'public_id', 'username', v_username, 'type', v_type)
    );
  end if;

  return jsonb_build_object(
    'status', case when v_affected > 0 then 'joined' else 'already_member' end,
    'conversation_id', p_conversation_id,
    'type', v_type,
    'role', case when v_type = 'channel' then 'subscriber' else 'member' end
  );
end;
$function$;

revoke all on function public.join_public_conversation_by_id(uuid) from public, anon;
grant execute on function public.join_public_conversation_by_id(uuid) to authenticated;
