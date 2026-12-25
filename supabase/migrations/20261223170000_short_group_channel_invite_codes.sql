-- Short, URL-safe invite aliases for group and channel links.
alter table public.conversation_invite_links
  add column if not exists short_code_hash text;

create unique index if not exists conversation_invite_links_short_code_hash_uidx
  on public.conversation_invite_links(short_code_hash)
  where short_code_hash is not null;

comment on column public.conversation_invite_links.short_code_hash is
  'SHA-256 of a 12-character URL-safe invite alias; raw aliases are never persisted.';

create or replace function public.create_named_conversation_invite(
  p_conversation_id uuid,
  p_link_name text default null,
  p_expires_at timestamptz default null,
  p_max_uses integer default null,
  p_requires_approval boolean default false
) returns jsonb
language plpgsql security definer set search_path = ''
as $function$
declare
  v_token text;
  v_short_code text;
  v_id uuid;
  v_can_revoke boolean;
  v_active_count integer;
  v_link_name text := nullif(btrim(coalesce(p_link_name, '')), '');
begin
  if auth.uid() is null then raise exception using errcode = '42501', message = 'not_authenticated'; end if;
  if not private.has_conversation_permission(p_conversation_id, 'CREATE_INVITE_LINK'::public.conversation_permission_v2, auth.uid()) then
    raise exception using errcode = '42501', message = 'create_invite_not_permitted';
  end if;
  if v_link_name is not null and char_length(v_link_name) > 60 then raise exception 'invite_name_too_long'; end if;
  if p_max_uses is not null and (p_max_uses < 1 or p_max_uses > 10000) then raise exception 'invalid_max_uses'; end if;
  if p_expires_at is not null and (p_expires_at <= now() or p_expires_at > now() + interval '1 year') then raise exception 'invalid_expiration'; end if;
  perform private.consume_conversation_rate_limit(p_conversation_id, 'create_invite', 5, 3600);

  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  v_short_code := translate(encode(extensions.gen_random_bytes(9), 'base64'), '+/', '-_');

  insert into public.conversation_invite_links (
    conversation_id, token_hash, short_code_hash, created_by, expires_at,
    max_uses, requires_approval, link_name
  ) values (
    p_conversation_id,
    encode(extensions.digest(v_token, 'sha256'), 'hex'),
    encode(extensions.digest(v_short_code, 'sha256'), 'hex'),
    auth.uid(), p_expires_at, p_max_uses, coalesce(p_requires_approval, false), v_link_name
  ) returning id into v_id;

  v_can_revoke := private.has_conversation_permission(p_conversation_id, 'REVOKE_INVITE_LINK'::public.conversation_permission_v2, auth.uid());
  select count(*) into v_active_count from public.conversation_invite_links
    where conversation_id = p_conversation_id and revoked_at is null
      and (expires_at is null or expires_at > now())
      and (max_uses is null or use_count < max_uses);

  insert into public.conversation_security_audit(conversation_id, actor_id, action, invite_link_id, details)
  values (p_conversation_id, auth.uid(), 'invite_created', v_id,
    jsonb_build_object('link_name', v_link_name, 'expires_at', p_expires_at,
      'max_uses', p_max_uses, 'requires_approval', coalesce(p_requires_approval, false),
      'short_code_issued', true));
  insert into public.group_audit_logs(conversation_id, actor_id, action, details)
  values (p_conversation_id, auth.uid(), 'invite_created',
    jsonb_build_object('invite_id', v_id, 'link_name', v_link_name, 'short_code_issued', true));

  return jsonb_build_object('id', v_id, 'token', v_short_code, 'short_code', v_short_code,
    'link_name', v_link_name, 'expires_at', p_expires_at, 'max_uses', p_max_uses,
    'requires_approval', coalesce(p_requires_approval, false), 'can_revoke', v_can_revoke,
    'active_count', v_active_count);
end;
$function$;

create or replace function public.join_conversation_with_invite(p_token text)
returns jsonb language plpgsql security definer
set search_path to 'public', 'private', 'extensions'
as $function$
declare
  v_link public.conversation_invite_links%rowtype;
  v_type text;
  v_join_approval boolean;
  v_uid uuid := auth.uid();
  v_rows integer;
  v_code text := btrim(coalesce(p_token, ''));
  v_hash text;
begin
  if v_uid is null then raise exception using errcode = '42501', message = 'not_authenticated'; end if;
  if length(v_code) = 64 and v_code ~* '^[a-f0-9]{64}$' then
    v_hash := encode(extensions.digest(lower(v_code), 'sha256'), 'hex');
  elsif length(v_code) = 12 and v_code ~ '^[A-Za-z0-9_-]{12}$' then
    v_hash := encode(extensions.digest(v_code, 'sha256'), 'hex');
  else raise exception 'invite_invalid';
  end if;

  select * into v_link from public.conversation_invite_links
    where token_hash = v_hash or short_code_hash = v_hash for update;
  if not found or v_link.revoked_at is not null then raise exception 'invite_invalid'; end if;
  if v_link.expires_at is not null and v_link.expires_at <= now() then raise exception 'invite_expired'; end if;
  if v_link.max_uses is not null and v_link.use_count >= v_link.max_uses then raise exception 'invite_limit_reached'; end if;
  perform private.consume_conversation_rate_limit(v_link.conversation_id, 'join_invite', 10, 60);

  if exists(select 1 from public.group_banned_members where conversation_id=v_link.conversation_id and user_id=v_uid) then
    raise exception using errcode='42501', message='user_banned';
  end if;
  if exists(select 1 from public.conversation_members where conversation_id=v_link.conversation_id and user_id=v_uid) then
    return jsonb_build_object('status','already_member','conversation_id',v_link.conversation_id);
  end if;

  select type, join_approval into v_type, v_join_approval from public.conversations where id=v_link.conversation_id;
  if v_type not in ('group','channel') then raise exception 'conversation_not_found'; end if;

  if v_link.requires_approval or coalesce(v_join_approval,false) then
    insert into public.conversation_join_requests(conversation_id,user_id,invite_link_id,status)
      values(v_link.conversation_id,v_uid,v_link.id,'pending')
      on conflict(conversation_id,user_id) do update
      set invite_link_id=excluded.invite_link_id,status='pending',created_at=now(),reviewed_by=null,reviewed_at=null;
    update public.conversation_invite_links set use_count=use_count+1 where id=v_link.id;
    insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id,invite_link_id)
      values(v_link.conversation_id,v_uid,'join_requested_by_invite',v_uid,v_link.id);
    return jsonb_build_object('status','pending_approval','conversation_id',v_link.conversation_id);
  end if;

  insert into public.conversation_members(conversation_id,user_id,role)
    values(v_link.conversation_id,v_uid,case when v_type='channel' then 'subscriber' else 'member' end)
    on conflict(conversation_id,user_id) do nothing;
  get diagnostics v_rows=row_count;
  if v_rows>0 then
    update public.conversation_invite_links set use_count=use_count+1 where id=v_link.id;
    insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id,invite_link_id)
      values(v_link.conversation_id,v_uid,'member_joined_by_invite',v_uid,v_link.id);
    insert into public.group_audit_logs(conversation_id,actor_id,action,target_user_id)
      values(v_link.conversation_id,v_uid,'joined_by_link',v_uid);
  end if;
  return jsonb_build_object('status','joined','conversation_id',v_link.conversation_id,
    'role',case when v_type='channel' then 'subscriber' else 'member' end);
end;
$function$;

create or replace function public.preview_conversation_invite(p_token text)
returns jsonb language plpgsql stable security definer set search_path = ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_code text := btrim(coalesce(p_token, ''));
  v_hash text;
  v_result jsonb;
begin
  if v_uid is null then raise exception using errcode = '42501', message = 'not_authenticated'; end if;
  if length(v_code) = 64 and v_code ~* '^[a-f0-9]{64}$' then
    v_hash := encode(extensions.digest(lower(v_code), 'sha256'), 'hex');
  elsif length(v_code) = 12 and v_code ~ '^[A-Za-z0-9_-]{12}$' then
    v_hash := encode(extensions.digest(v_code, 'sha256'), 'hex');
  else return null;
  end if;

  select jsonb_build_object(
    'invite_id', l.id, 'conversation_id', c.id, 'type', c.type, 'title', c.title,
    'description', c.description, 'avatar_url', c.avatar_url, 'username', c.username,
    'is_public', c.is_public, 'join_approval', coalesce(c.join_approval,false),
    'requires_approval', (coalesce(l.requires_approval,false) or coalesce(c.join_approval,false)),
    'link_name', l.link_name, 'expires_at', l.expires_at, 'max_uses', l.max_uses,
    'use_count', l.use_count,
    'is_member', exists(select 1 from public.conversation_members m where m.conversation_id=c.id and m.user_id=v_uid),
    'is_banned', exists(select 1 from public.group_banned_members b where b.conversation_id=c.id and b.user_id=v_uid),
    'request_pending', (
      exists(select 1 from public.conversation_join_requests r where r.conversation_id=c.id and r.user_id=v_uid and r.status='pending')
      or exists(select 1 from public.group_join_requests r where r.conversation_id=c.id and r.user_id=v_uid and r.status='pending')
    ),
    'member_count', case when coalesce(c.group_hide_members,false) then null
      else (select count(*) from public.conversation_members m where m.conversation_id=c.id) end
  ) into v_result
  from public.conversation_invite_links l
  join public.conversations c on c.id=l.conversation_id
  where (l.token_hash=v_hash or l.short_code_hash=v_hash)
    and l.revoked_at is null
    and (l.expires_at is null or l.expires_at>now())
    and (l.max_uses is null or l.use_count<l.max_uses)
    and c.type in ('group','channel');
  return v_result;
end;
$function$;
