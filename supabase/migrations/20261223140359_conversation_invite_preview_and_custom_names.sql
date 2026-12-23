-- Named invite links and authenticated-only, read-only preview RPCs.
alter table public.conversation_invite_links
  add column if not exists link_name text;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.conversation_invite_links'::regclass
      and conname = 'conversation_invite_links_link_name_length_check'
  ) then
    alter table public.conversation_invite_links
      add constraint conversation_invite_links_link_name_length_check
      check (link_name is null or char_length(link_name) between 1 and 60);
  end if;
end $$;

create or replace function public.create_named_conversation_invite(
  p_conversation_id uuid,
  p_link_name text default null,
  p_expires_at timestamptz default null,
  p_max_uses integer default null,
  p_requires_approval boolean default false
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_token text;
  v_id uuid;
  v_can_revoke boolean;
  v_active_count integer;
  v_link_name text := nullif(btrim(coalesce(p_link_name, '')), '');
begin
  if auth.uid() is null then
    raise exception using errcode = '42501', message = 'not_authenticated';
  end if;
  if not private.has_conversation_permission(
    p_conversation_id,
    'CREATE_INVITE_LINK'::public.conversation_permission_v2,
    auth.uid()
  ) then
    raise exception using errcode = '42501', message = 'create_invite_not_permitted';
  end if;
  if v_link_name is not null and char_length(v_link_name) > 60 then
    raise exception 'invite_name_too_long';
  end if;
  if p_max_uses is not null and (p_max_uses < 1 or p_max_uses > 10000) then
    raise exception 'invalid_max_uses';
  end if;
  if p_expires_at is not null and
     (p_expires_at <= now() or p_expires_at > now() + interval '1 year') then
    raise exception 'invalid_expiration';
  end if;

  perform private.consume_conversation_rate_limit(
    p_conversation_id, 'create_invite', 5, 3600
  );

  v_token := encode(extensions.gen_random_bytes(32), 'hex');

  insert into public.conversation_invite_links (
    conversation_id, token_hash, created_by, expires_at,
    max_uses, requires_approval, link_name
  )
  values (
    p_conversation_id,
    encode(extensions.digest(v_token, 'sha256'), 'hex'),
    auth.uid(),
    p_expires_at,
    p_max_uses,
    coalesce(p_requires_approval, false),
    v_link_name
  )
  returning id into v_id;

  v_can_revoke := private.has_conversation_permission(
    p_conversation_id,
    'REVOKE_INVITE_LINK'::public.conversation_permission_v2,
    auth.uid()
  );

  select count(*) into v_active_count
  from public.conversation_invite_links
  where conversation_id = p_conversation_id
    and revoked_at is null
    and (expires_at is null or expires_at > now())
    and (max_uses is null or use_count < max_uses);

  insert into public.conversation_security_audit (
    conversation_id, actor_id, action, invite_link_id, details
  )
  values (
    p_conversation_id, auth.uid(), 'invite_created', v_id,
    jsonb_build_object(
      'link_name', v_link_name,
      'expires_at', p_expires_at,
      'max_uses', p_max_uses,
      'requires_approval', coalesce(p_requires_approval, false)
    )
  );

  insert into public.group_audit_logs (
    conversation_id, actor_id, action, details
  )
  values (
    p_conversation_id, auth.uid(), 'invite_created',
    jsonb_build_object('invite_id', v_id, 'link_name', v_link_name)
  );

  return jsonb_build_object(
    'id', v_id,
    'token', v_token,
    'link_name', v_link_name,
    'expires_at', p_expires_at,
    'max_uses', p_max_uses,
    'requires_approval', coalesce(p_requires_approval, false),
    'can_revoke', v_can_revoke,
    'active_count', v_active_count
  );
end;
$function$;

revoke all on function public.create_named_conversation_invite(uuid, text, timestamptz, integer, boolean)
  from public, anon;
grant execute on function public.create_named_conversation_invite(uuid, text, timestamptz, integer, boolean)
  to authenticated;

create or replace function public.preview_conversation_invite(p_token text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_token text := lower(btrim(coalesce(p_token, '')));
  v_result jsonb;
begin
  if v_uid is null then
    raise exception using errcode = '42501', message = 'not_authenticated';
  end if;
  if length(v_token) <> 64 or v_token !~ '^[a-f0-9]{64}$' then
    return null;
  end if;

  select jsonb_build_object(
    'invite_id', l.id,
    'conversation_id', c.id,
    'type', c.type,
    'title', c.title,
    'description', c.description,
    'avatar_url', c.avatar_url,
    'username', c.username,
    'is_public', c.is_public,
    'join_approval', coalesce(c.join_approval, false),
    'requires_approval', (coalesce(l.requires_approval, false) or coalesce(c.join_approval, false)),
    'link_name', l.link_name,
    'expires_at', l.expires_at,
    'max_uses', l.max_uses,
    'use_count', l.use_count,
    'is_member', exists (
      select 1 from public.conversation_members m
      where m.conversation_id = c.id and m.user_id = v_uid
    ),
    'is_banned', exists (
      select 1 from public.group_banned_members b
      where b.conversation_id = c.id and b.user_id = v_uid
    ),
    'member_count', case
      when coalesce(c.group_hide_members, false) then null
      else (select count(*) from public.conversation_members m where m.conversation_id = c.id)
    end
  )
  into v_result
  from public.conversation_invite_links l
  join public.conversations c on c.id = l.conversation_id
  where l.token_hash = encode(extensions.digest(v_token, 'sha256'), 'hex')
    and l.revoked_at is null
    and (l.expires_at is null or l.expires_at > now())
    and (l.max_uses is null or l.use_count < l.max_uses)
    and c.type in ('group', 'channel');

  return v_result;
end;
$function$;

revoke all on function public.preview_conversation_invite(text) from public, anon;
grant execute on function public.preview_conversation_invite(text) to authenticated;

create or replace function public.preview_public_conversation(p_lookup text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_lookup text := lower(replace(btrim(coalesce(p_lookup, '')), '@', ''));
  v_id uuid;
  v_result jsonb;
begin
  if v_uid is null then
    raise exception using errcode = '42501', message = 'not_authenticated';
  end if;
  if v_lookup = '' then
    return null;
  end if;

  if v_lookup ~* '^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$' then
    v_id := v_lookup::uuid;
  end if;

  select jsonb_build_object(
    'conversation_id', c.id,
    'type', c.type,
    'title', c.title,
    'description', c.description,
    'avatar_url', c.avatar_url,
    'username', c.username,
    'is_public', c.is_public,
    'join_approval', coalesce(c.join_approval, false),
    'requires_approval', coalesce(c.join_approval, false),
    'is_member', exists (
      select 1 from public.conversation_members m
      where m.conversation_id = c.id and m.user_id = v_uid
    ),
    'is_banned', exists (
      select 1 from public.group_banned_members b
      where b.conversation_id = c.id and b.user_id = v_uid
    ),
    'member_count', case
      when coalesce(c.group_hide_members, false) then null
      else (select count(*) from public.conversation_members m where m.conversation_id = c.id)
    end
  )
  into v_result
  from public.conversations c
  where c.is_public = true
    and c.type in ('group', 'channel')
    and (
      (v_id is not null and c.id = v_id)
      or lower(coalesce(c.username, '')) = v_lookup
    )
  order by case when v_id is not null and c.id = v_id then 0 else 1 end
  limit 1;

  return v_result;
end;
$function$;

revoke all on function public.preview_public_conversation(text) from public, anon;
grant execute on function public.preview_public_conversation(text) to authenticated;

create or replace function public.get_active_conversation_invite(p_conversation_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = 'public', 'private'
as $function$
declare
  v_link public.conversation_invite_links%rowtype;
  v_can_revoke boolean;
  v_count integer;
begin
  if public.conversation_actor_role(p_conversation_id, auth.uid()) is null then
    raise exception using errcode = '42501', message = 'not_a_member';
  end if;
  if not private.has_conversation_permission(p_conversation_id, 'CREATE_INVITE_LINK'::public.conversation_permission_v2, auth.uid())
     and not private.has_conversation_permission(p_conversation_id, 'REVOKE_INVITE_LINK'::public.conversation_permission_v2, auth.uid()) then
    raise exception using errcode = '42501', message = 'invite_management_not_permitted';
  end if;

  v_can_revoke := private.has_conversation_permission(p_conversation_id, 'REVOKE_INVITE_LINK'::public.conversation_permission_v2, auth.uid());
  select count(*) into v_count
  from public.conversation_invite_links
  where conversation_id = p_conversation_id
    and revoked_at is null
    and (expires_at is null or expires_at > now())
    and (max_uses is null or use_count < max_uses);

  select * into v_link
  from public.conversation_invite_links
  where conversation_id = p_conversation_id
    and revoked_at is null
    and (expires_at is null or expires_at > now())
    and (max_uses is null or use_count < max_uses)
  order by created_at desc
  limit 1;

  if not found then
    return jsonb_build_object('active_count', 0, 'can_revoke', v_can_revoke);
  end if;

  return jsonb_build_object(
    'id', v_link.id,
    'created_at', v_link.created_at,
    'expires_at', v_link.expires_at,
    'max_uses', v_link.max_uses,
    'use_count', v_link.use_count,
    'requires_approval', v_link.requires_approval,
    'link_name', v_link.link_name,
    'active_count', v_count,
    'can_revoke', v_can_revoke
  );
end;
$function$;

grant execute on function public.get_active_conversation_invite(uuid) to authenticated;
