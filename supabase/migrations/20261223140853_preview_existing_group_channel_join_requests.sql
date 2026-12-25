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
    'request_pending', (
      exists (
        select 1 from public.conversation_join_requests r
        where r.conversation_id = c.id and r.user_id = v_uid and r.status = 'pending'
      )
      or exists (
        select 1 from public.group_join_requests r
        where r.conversation_id = c.id and r.user_id = v_uid and r.status = 'pending'
      )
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
    'request_pending', (
      exists (
        select 1 from public.conversation_join_requests r
        where r.conversation_id = c.id and r.user_id = v_uid and r.status = 'pending'
      )
      or exists (
        select 1 from public.group_join_requests r
        where r.conversation_id = c.id and r.user_id = v_uid and r.status = 'pending'
      )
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
