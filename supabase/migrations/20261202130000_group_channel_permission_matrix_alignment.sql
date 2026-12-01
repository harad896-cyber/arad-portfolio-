-- Align the role-permission matrix with the Flutter controls and enforce type-specific roles.
begin;

alter table public.conversation_role_permissions
  drop constraint if exists conversation_role_permissions_permission_key_check;
alter table public.conversation_role_permissions
  add constraint conversation_role_permissions_permission_key_check
  check (permission_key in (
    'send_messages','send_media','add_members','remove_members',
    'create_invite_link','revoke_invite_link','pin_messages',
    'delete_messages','edit_group_info','mention_all','mute_members',
    'approve_join','react','comment','view_members'
  ));

create or replace function public.has_conversation_permission(
  p_conversation_id uuid,
  p_permission text,
  p_user_id uuid default auth.uid()
) returns boolean
language plpgsql stable security definer set search_path=''
as $$
declare v_type text; v_role text; v_enabled boolean;
begin
  if p_permission not in (
    'send_messages','send_media','add_members','remove_members',
    'create_invite_link','revoke_invite_link','pin_messages',
    'delete_messages','edit_group_info','mention_all','mute_members',
    'approve_join','react','comment','view_members'
  ) then return false; end if;

  select c.type into v_type from public.conversations c where c.id=p_conversation_id;
  if v_type not in ('group','channel') then return false; end if;
  v_role := public.conversation_actor_role(p_conversation_id,p_user_id);
  if v_role is null then return false; end if;

  -- Broadcast channels never allow subscribers or moderators to publish.
  if v_type='channel' and p_permission in ('send_messages','send_media') then
    return v_role in ('owner','admin');
  end if;

  select rp.enabled into v_enabled
  from public.conversation_role_permissions rp
  where rp.conversation_id=p_conversation_id
    and rp.role=v_role and rp.permission_key=p_permission;
  if found then return coalesce(v_enabled,false); end if;

  if v_role='owner' then return true; end if;
  if v_type='group' then
    if v_role='admin' then return true; end if;
    if v_role='moderator' then
      return p_permission in ('send_messages','send_media','pin_messages','delete_messages','mention_all','mute_members','react','view_members');
    end if;
    if v_role='member' then
      return p_permission in ('send_messages','send_media','react','view_members');
    end if;
  elsif v_type='channel' then
    if v_role='admin' then return true; end if;
    if v_role='moderator' then
      return p_permission in ('react','comment','view_members','approve_join');
    end if;
    if v_role='subscriber' then
      return p_permission in ('react','comment','view_members');
    end if;
  end if;
  return false;
end $$;

create or replace function public.set_conversation_role_permission(
  p_conversation_id uuid,p_role text,p_permission text,p_enabled boolean
) returns void
language plpgsql security definer set search_path=''
as $$
declare v_type text; v_actor_role text;
begin
  if not public.has_conversation_permission(p_conversation_id,'edit_group_info',auth.uid()) then
    raise exception 'permission_denied' using errcode='42501';
  end if;
  select c.type into v_type from public.conversations c where c.id=p_conversation_id;
  v_actor_role := public.conversation_actor_role(p_conversation_id,auth.uid());

  if p_permission not in (
    'send_messages','send_media','add_members','remove_members',
    'create_invite_link','revoke_invite_link','pin_messages',
    'delete_messages','edit_group_info','mention_all','mute_members',
    'approve_join','react','comment','view_members'
  ) then raise exception 'invalid_permission'; end if;

  if p_role='owner' or p_role not in ('admin','moderator','member','subscriber') then
    raise exception 'invalid_role';
  end if;
  if (v_type='group' and p_role='subscriber') or (v_type='channel' and p_role='member') then
    raise exception 'role_not_valid_for_conversation_type' using errcode='22023';
  end if;
  if p_role='admin' and v_actor_role <> 'owner' then
    raise exception 'only_owner_can_change_admin_permissions' using errcode='42501';
  end if;
  if v_type='channel' and p_permission in ('send_messages','send_media') and p_role <> 'admin' then
    if p_enabled then raise exception 'channel_posting_is_admin_only' using errcode='42501'; end if;
  end if;

  insert into public.conversation_role_permissions(conversation_id,role,permission_key,enabled,updated_by,updated_at)
  values(p_conversation_id,p_role,p_permission,p_enabled,auth.uid(),now())
  on conflict(conversation_id,role,permission_key) do update
    set enabled=excluded.enabled,updated_by=excluded.updated_by,updated_at=now();

  insert into public.conversation_security_audit(conversation_id,actor_id,action,details)
  values(p_conversation_id,auth.uid(),'permission_changed',
    jsonb_build_object('role',p_role,'permission',p_permission,'enabled',p_enabled,'conversation_type',v_type));
end $$;

create or replace function public.get_conversation_permission_matrix(p_conversation_id uuid)
returns table(role text,permission_key text,enabled boolean)
language plpgsql stable security definer set search_path=''
as $$
declare v_type text;
begin
  if not public.has_conversation_permission(p_conversation_id,'edit_group_info',auth.uid()) then
    raise exception 'permission_denied' using errcode='42501';
  end if;
  select c.type into v_type from public.conversations c where c.id=p_conversation_id;
  return query
    select rp.role,rp.permission_key,rp.enabled
    from public.conversation_role_permissions rp
    where rp.conversation_id=p_conversation_id
      and (case when v_type='group'
        then rp.role in ('admin','moderator','member')
        else rp.role in ('admin','moderator','subscriber') end)
    order by case rp.role when 'admin' then 1 when 'moderator' then 2 else 3 end,rp.permission_key;
end $$;

-- Backfill only missing keys; never overwrite a manager's existing choices.
insert into public.conversation_role_permissions(conversation_id,role,permission_key,enabled)
select c.id,r.role,p.permission_key,
  case
    when r.role='owner' then true
    when r.role='admin' then true
    when c.type='group' and r.role='moderator'
      then p.permission_key in ('send_messages','send_media','pin_messages','delete_messages','mention_all','mute_members','react','view_members')
    when c.type='group' and r.role='member'
      then p.permission_key in ('send_messages','send_media','react','view_members')
    when c.type='channel' and r.role='moderator'
      then p.permission_key in ('react','comment','view_members','approve_join')
    when c.type='channel' and r.role='subscriber'
      then p.permission_key in ('react','comment','view_members')
    else false
  end
from public.conversations c
cross join lateral unnest(
  case when c.type='group'
    then array['owner','admin','moderator','member']::text[]
    else array['owner','admin','moderator','subscriber']::text[]
  end
) as r(role)
cross join lateral unnest(array['send_media','react','comment','view_members']::text[]) as p(permission_key)
where c.type in ('group','channel')
on conflict(conversation_id,role,permission_key) do nothing;

commit;
