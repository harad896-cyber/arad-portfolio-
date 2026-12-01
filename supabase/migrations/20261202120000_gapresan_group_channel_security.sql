-- GapResan: strict, role-based separation of groups and broadcast channels.
create extension if not exists pgcrypto;

create table if not exists public.conversation_role_permissions (
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  role text not null check (role in ('owner','admin','moderator','member','subscriber')),
  permission_key text not null check (permission_key in (
    'send_messages','add_members','remove_members','create_invite_link','revoke_invite_link',
    'pin_messages','delete_messages','edit_group_info','mention_all',
    'mute_members','approve_join'
  )),
  enabled boolean not null default false,
  updated_by uuid references auth.users(id),
  updated_at timestamptz not null default now(),
  primary key (conversation_id, role, permission_key)
);

create table if not exists public.conversation_invite_links (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  token_hash text not null unique,
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  expires_at timestamptz,
  max_uses integer check (max_uses is null or max_uses > 0),
  use_count integer not null default 0 check (use_count >= 0),
  requires_approval boolean not null default false,
  revoked_at timestamptz
);

create table if not exists public.conversation_join_requests (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  invite_link_id uuid references public.conversation_invite_links(id) on delete set null,
  status text not null default 'pending' check (status in ('pending','approved','rejected','cancelled')),
  created_at timestamptz not null default now(),
  reviewed_by uuid references auth.users(id),
  reviewed_at timestamptz,
  unique (conversation_id,user_id)
);

create table if not exists public.conversation_security_audit (
  id bigint generated always as identity primary key,
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  actor_id uuid references auth.users(id),
  action text not null,
  target_user_id uuid references auth.users(id),
  invite_link_id uuid references public.conversation_invite_links(id),
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists conversation_invite_links_conversation_idx on public.conversation_invite_links(conversation_id);
create index if not exists conversation_join_requests_pending_idx on public.conversation_join_requests(conversation_id,status);
create index if not exists conversation_security_audit_conversation_idx on public.conversation_security_audit(conversation_id,created_at desc);

alter table public.conversation_role_permissions enable row level security;
alter table public.conversation_invite_links enable row level security;
alter table public.conversation_join_requests enable row level security;
alter table public.conversation_security_audit enable row level security;
revoke all on public.conversation_role_permissions, public.conversation_invite_links,
  public.conversation_join_requests, public.conversation_security_audit from anon, authenticated;

create or replace function public.conversation_actor_role(p_conversation_id uuid, p_user_id uuid default auth.uid())
returns text language plpgsql stable security definer set search_path=''
as $$
declare v_type text; v_owner uuid; v_role text;
begin
  if p_user_id is null then return null; end if;
  select c.type,c.created_by into v_type,v_owner from public.conversations c where c.id=p_conversation_id;
  if not found or v_type not in ('group','channel') then return null; end if;
  if v_owner=p_user_id then return 'owner'; end if;
  select ca.role into v_role from public.conversation_admins ca
   where ca.conversation_id=p_conversation_id and ca.user_id=p_user_id limit 1;
  if v_role in ('owner','admin','moderator') then return v_role; end if;
  select cm.role into v_role from public.conversation_members cm
   where cm.conversation_id=p_conversation_id and cm.user_id=p_user_id limit 1;
  if v_type='channel' and v_role='member' then return 'subscriber'; end if;
  if v_role in ('admin','owner','moderator','member','subscriber') then return v_role; end if;
  return null;
end $$;

create or replace function public.has_conversation_permission(p_conversation_id uuid,p_permission text,p_user_id uuid default auth.uid())
returns boolean language plpgsql stable security definer set search_path=''
as $$
declare v_type text; v_role text; v_enabled boolean;
begin
  if p_permission not in ('send_messages','add_members','remove_members','create_invite_link','revoke_invite_link','pin_messages','delete_messages','edit_group_info','mention_all','mute_members','approve_join') then return false; end if;
  select c.type into v_type from public.conversations c where c.id=p_conversation_id;
  v_role := public.conversation_actor_role(p_conversation_id,p_user_id);
  if v_role is null then return false; end if;
  if v_type='channel' then
    if p_permission='send_messages' then return v_role in ('owner','admin'); end if;
  end if;
  select rp.enabled into v_enabled from public.conversation_role_permissions rp
   where rp.conversation_id=p_conversation_id and rp.role=v_role and rp.permission_key=p_permission;
  if found then return coalesce(v_enabled,false); end if;
  if v_role='owner' then return true; end if;
  if v_type='group' then
    if v_role='admin' then return true; end if;
    if v_role='moderator' then return p_permission in ('send_messages','pin_messages','delete_messages','mention_all','mute_members'); end if;
    if v_role='member' then return p_permission in ('send_messages'); end if;
  end if;
  if v_type='channel' and v_role='admin' then return true; end if;
  return false;
end $$;

create or replace function public.get_conversation_access(p_conversation_id uuid)
returns jsonb language plpgsql stable security definer set search_path=''
as $$
declare v_type text; v_role text; v_permissions jsonb;
begin
  select c.type into v_type from public.conversations c where c.id=p_conversation_id;
  v_role := public.conversation_actor_role(p_conversation_id,auth.uid());
  if v_role is null then raise exception 'not_conversation_member' using errcode='42501'; end if;
  select coalesce(jsonb_object_agg(k,public.has_conversation_permission(p_conversation_id,k,auth.uid())),'{}'::jsonb)
    into v_permissions
    from unnest(array['send_messages','add_members','remove_members','create_invite_link','revoke_invite_link','pin_messages','delete_messages','edit_group_info','mention_all','mute_members','approve_join']) k;
  return jsonb_build_object('type',v_type,'role',v_role,'permissions',v_permissions);
end $$;

create or replace function public.set_conversation_role_permission(p_conversation_id uuid,p_role text,p_permission text,p_enabled boolean)
returns void language plpgsql security definer set search_path=''
as $$
declare v_type text;
begin
  if not public.has_conversation_permission(p_conversation_id,'edit_group_info',auth.uid()) then
    raise exception 'permission_denied' using errcode='42501';
  end if;
  select c.type into v_type from public.conversations c where c.id=p_conversation_id;
  if p_role='owner' or p_role not in ('admin','moderator','member','subscriber') then raise exception 'invalid_role'; end if;
  if p_role='admin' and public.conversation_actor_role(p_conversation_id,auth.uid()) <> 'owner' then raise exception 'only_owner_can_change_admin_permissions' using errcode='42501'; end if;
  if v_type='channel' and (p_permission='send_messages' or p_role in ('member','subscriber','moderator')) then
    if p_permission='send_messages' then raise exception 'channel_posting_is_admin_only'; end if;
  end if;
  insert into public.conversation_role_permissions(conversation_id,role,permission_key,enabled,updated_by,updated_at)
  values(p_conversation_id,p_role,p_permission,p_enabled,auth.uid(),now())
  on conflict(conversation_id,role,permission_key) do update
    set enabled=excluded.enabled,updated_by=excluded.updated_by,updated_at=now();
  insert into public.conversation_security_audit(conversation_id,actor_id,action,details)
  values(p_conversation_id,auth.uid(),'permission_changed',jsonb_build_object('role',p_role,'permission',p_permission,'enabled',p_enabled));
end $$;

create or replace function public.create_secure_conversation_invite(
  p_conversation_id uuid,p_expires_at timestamptz default null,p_max_uses integer default null,p_requires_approval boolean default false
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_token text; v_id uuid; v_type text; v_join_approval boolean; v_requires_approval boolean;
begin
  if not public.has_conversation_permission(p_conversation_id,'create_invite_link',auth.uid()) then
    raise exception 'permission_denied' using errcode='42501';
  end if;
  if p_max_uses is not null and p_max_uses < 1 then raise exception 'invalid_max_uses'; end if;
  if p_expires_at is not null and p_expires_at <= now() then raise exception 'expiry_must_be_future'; end if;
  select c.type,coalesce(c.join_approval,false) into v_type,v_join_approval from public.conversations c where c.id=p_conversation_id;
  v_requires_approval := coalesce(p_requires_approval,false) or coalesce(v_join_approval,false);
  v_token := encode(extensions.gen_random_bytes(32),'hex');
  insert into public.conversation_invite_links(conversation_id,token_hash,created_by,expires_at,max_uses,requires_approval)
  values(p_conversation_id,encode(extensions.digest(v_token,'sha256'),'hex'),auth.uid(),p_expires_at,p_max_uses,v_requires_approval)
  returning id into v_id;
  insert into public.conversation_security_audit(conversation_id,actor_id,action,invite_link_id,details)
  values(p_conversation_id,auth.uid(),'invite_created',v_id,jsonb_build_object('expires_at',p_expires_at,'max_uses',p_max_uses,'requires_approval',v_requires_approval));
  return jsonb_build_object('id',v_id,'token',v_token,'type',v_type,'expires_at',p_expires_at,'max_uses',p_max_uses,'requires_approval',v_requires_approval);
end $$;

create or replace function public.revoke_secure_conversation_invite(p_invite_link_id uuid)
returns void language plpgsql security definer set search_path=''
as $$
declare v_conversation_id uuid;
begin
  select l.conversation_id into v_conversation_id from public.conversation_invite_links l where l.id=p_invite_link_id and l.revoked_at is null;
  if v_conversation_id is null then raise exception 'invite_not_active'; end if;
  if not public.has_conversation_permission(v_conversation_id,'revoke_invite_link',auth.uid()) then raise exception 'permission_denied' using errcode='42501'; end if;
  update public.conversation_invite_links set revoked_at=now() where id=p_invite_link_id;
  insert into public.conversation_security_audit(conversation_id,actor_id,action,invite_link_id)
  values(v_conversation_id,auth.uid(),'invite_revoked',p_invite_link_id);
end $$;

create or replace function public.join_conversation_with_invite(p_token text)
returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_link public.conversation_invite_links%rowtype; v_type text; v_role text; v_uid uuid:=auth.uid();
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode='42501'; end if;
  select * into v_link from public.conversation_invite_links
   where token_hash=encode(extensions.digest(p_token,'sha256'),'hex') for update;
  if not found or v_link.revoked_at is not null then raise exception 'invite_invalid'; end if;
  if v_link.expires_at is not null and v_link.expires_at<=now() then raise exception 'invite_expired'; end if;
  if v_link.max_uses is not null and v_link.use_count>=v_link.max_uses then raise exception 'invite_limit_reached'; end if;
  select c.type into v_type from public.conversations c where c.id=v_link.conversation_id;
  if exists(select 1 from public.conversation_members m where m.conversation_id=v_link.conversation_id and m.user_id=v_uid) then
    return jsonb_build_object('status','already_member','conversation_id',v_link.conversation_id);
  end if;
  update public.conversation_invite_links set use_count=use_count+1 where id=v_link.id;
  if v_link.requires_approval then
    insert into public.conversation_join_requests(conversation_id,user_id,invite_link_id,status)
    values(v_link.conversation_id,v_uid,v_link.id,'pending')
    on conflict(conversation_id,user_id) do update set status='pending',invite_link_id=excluded.invite_link_id,created_at=now(),reviewed_by=null,reviewed_at=null;
    return jsonb_build_object('status','pending_approval','conversation_id',v_link.conversation_id);
  end if;
  insert into public.conversation_members(conversation_id,user_id,role)
  values(v_link.conversation_id,v_uid,'member')
  on conflict(conversation_id,user_id) do nothing;
  return jsonb_build_object('status','joined','conversation_id',v_link.conversation_id);
end $$;

create or replace function public.review_conversation_join_request(p_request_id uuid,p_approve boolean)
returns void language plpgsql security definer set search_path=''
as $$
declare v_request public.conversation_join_requests%rowtype; v_type text;
begin
  select * into v_request from public.conversation_join_requests where id=p_request_id for update;
  if not found then raise exception 'request_not_found'; end if;
  if not public.has_conversation_permission(v_request.conversation_id,'approve_join',auth.uid()) then raise exception 'permission_denied' using errcode='42501'; end if;
  update public.conversation_join_requests set status=case when p_approve then 'approved' else 'rejected' end,reviewed_by=auth.uid(),reviewed_at=now() where id=p_request_id;
  if p_approve then
    select c.type into v_type from public.conversations c where c.id=v_request.conversation_id;
    insert into public.conversation_members(conversation_id,user_id,role)
    values(v_request.conversation_id,v_request.user_id,'member')
    on conflict(conversation_id,user_id) do nothing;
  end if;
  insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id,details)
  values(v_request.conversation_id,auth.uid(),case when p_approve then 'join_request_approved' else 'join_request_rejected' end,v_request.user_id,jsonb_build_object('request_id',p_request_id));
end $$;

create or replace function public.leave_conversation(p_conversation_id uuid)
returns void language plpgsql security definer set search_path=''
as $$
declare v_uid uuid:=auth.uid();
begin
  if v_uid is null then raise exception 'not_authenticated'; end if;
  if exists(select 1 from public.conversations c where c.id=p_conversation_id and c.created_by=v_uid) then raise exception 'owner_must_transfer_ownership'; end if;
  delete from public.conversation_members where conversation_id=p_conversation_id and user_id=v_uid;
  if not found then raise exception 'not_conversation_member'; end if;
end $$;

create or replace function private.enforce_group_channel_message_permission()
returns trigger language plpgsql security definer set search_path=''
as $$
declare v_type text;
begin
  select c.type into v_type from public.conversations c where c.id=new.conversation_id;
  if v_type='channel' and not public.has_conversation_permission(new.conversation_id,'send_messages',new.sender_id) then
    raise exception 'channel_admins_only' using errcode='42501';
  end if;
  if v_type='group' and not public.has_conversation_permission(new.conversation_id,'send_messages',new.sender_id) then
    raise exception 'group_send_permission_denied' using errcode='42501';
  end if;
  return new;
end $$;

drop trigger if exists messages_channel_admin_only on public.messages;
drop trigger if exists messages_group_channel_permission on public.messages;
create trigger messages_group_channel_permission before insert on public.messages
for each row execute function private.enforce_group_channel_message_permission();

revoke all on function private.enforce_group_channel_message_permission() from public,anon,authenticated;
revoke all on function public.conversation_actor_role(uuid,uuid),public.has_conversation_permission(uuid,text,uuid),
  public.get_conversation_access(uuid),public.set_conversation_role_permission(uuid,text,text,boolean),
  public.create_secure_conversation_invite(uuid,timestamptz,integer,boolean),public.revoke_secure_conversation_invite(uuid),
  public.join_conversation_with_invite(text),public.review_conversation_join_request(uuid,boolean),public.leave_conversation(uuid) from public,anon;
grant execute on function public.get_conversation_access(uuid),public.set_conversation_role_permission(uuid,text,text,boolean),
  public.create_secure_conversation_invite(uuid,timestamptz,integer,boolean),public.revoke_secure_conversation_invite(uuid),
  public.join_conversation_with_invite(text),public.review_conversation_join_request(uuid,boolean),public.leave_conversation(uuid) to authenticated;

-- Baseline grants are initialized per existing group/channel; no cross-type permission inheritance.
do $$
declare c record; r text; p text; v boolean;
begin
  for c in select id,type from public.conversations where type in ('group','channel') loop
    for r in select unnest(case when c.type='group' then array['owner','admin','moderator','member'] else array['owner','admin','moderator','subscriber'] end) loop
      for p in select unnest(array['send_messages','add_members','create_invite_link','revoke_invite_link','pin_messages','delete_messages','edit_group_info','mention_all','mute_members','approve_join']) loop
        v := case
          when r='owner' then true
          when c.type='channel' and p='send_messages' then r in ('owner','admin')
          when r='admin' then true
          when p='remove_members' and r='moderator' then false
          when c.type='group' and r='moderator' then p in ('send_messages','pin_messages','delete_messages','mention_all','mute_members')
          when c.type='group' and r='member' then p='send_messages'
          else false end;
        insert into public.conversation_role_permissions(conversation_id,role,permission_key,enabled)
        values(c.id,r,p,v) on conflict do nothing;
      end loop;
    end loop;
  end loop;
end $$;

-- Existing owner/admin resolution is retained; new writes are guarded by the trigger.


create table if not exists public.conversation_reports (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  reporter_id uuid not null references auth.users(id) on delete cascade,
  reason text not null check (char_length(reason) between 3 and 2000),
  status text not null default 'open' check (status in ('open','reviewing','resolved','dismissed')),
  created_at timestamptz not null default now()
);
alter table public.conversation_reports enable row level security;
revoke all on public.conversation_reports from anon, authenticated;

create or replace function public.report_conversation(p_conversation_id uuid,p_reason text)
returns uuid language plpgsql security definer set search_path=''
as $$
declare v_id uuid;
begin
  if auth.uid() is null then raise exception 'not_authenticated' using errcode='42501'; end if;
  if length(trim(coalesce(p_reason,''))) < 3 or length(trim(p_reason)) > 2000 then raise exception 'invalid_report_reason'; end if;
  if not exists(select 1 from public.conversations c where c.id=p_conversation_id) then raise exception 'conversation_not_found'; end if;
  insert into public.conversation_reports(conversation_id,reporter_id,reason)
  values(p_conversation_id,auth.uid(),trim(p_reason)) returning id into v_id;
  insert into public.conversation_security_audit(conversation_id,actor_id,action,details)
  values(p_conversation_id,auth.uid(),'conversation_reported',jsonb_build_object('report_id',v_id));
  return v_id;
end $$;
revoke all on function public.report_conversation(uuid,text) from public,anon;
grant execute on function public.report_conversation(uuid,text) to authenticated;


-- Group and channel membership mutations are deliberately separate RPCs.
drop function if exists public.add_group_members(uuid,uuid[]);
create function public.add_group_members(p_conversation_id uuid,p_user_ids uuid[])
returns integer language plpgsql security definer set search_path=''
as $$
declare v_added integer:=0; v_id uuid;
begin
  if not public.has_conversation_permission(p_conversation_id,'add_members',auth.uid()) then
    raise exception 'permission_denied' using errcode='42501';
  end if;
  if not exists(select 1 from public.conversations where id=p_conversation_id and type='group') then raise exception 'not_group'; end if;
  insert into public.conversation_members(conversation_id,user_id,role)
  select p_conversation_id,x,'member' from unnest(coalesce(p_user_ids,array[]::uuid[])) x
  where x<>auth.uid() on conflict(conversation_id,user_id) do nothing;
  get diagnostics v_added=row_count;
  return v_added;
end $$;

create or replace function public.add_channel_subscribers(p_conversation_id uuid,p_user_ids uuid[])
returns integer language plpgsql security definer set search_path=''
as $$
declare v_added integer:=0;
begin
  if not public.has_conversation_permission(p_conversation_id,'add_members',auth.uid()) then raise exception 'permission_denied' using errcode='42501'; end if;
  if not exists(select 1 from public.conversations where id=p_conversation_id and type='channel') then raise exception 'not_channel'; end if;
  insert into public.conversation_members(conversation_id,user_id,role)
  select p_conversation_id,x,'member' from unnest(coalesce(p_user_ids,array[]::uuid[])) x
  where x<>auth.uid() on conflict(conversation_id,user_id) do nothing;
  get diagnostics v_added=row_count;
  return v_added;
end $$;

create or replace function public.remove_group_member(p_conversationId uuid,p_user_id uuid)
returns boolean language plpgsql security definer set search_path=''
as $$
declare v_cid uuid:=p_conversationId;
begin
  if not public.has_conversation_permission(v_cid,'remove_members',auth.uid()) then raise exception 'permission_denied' using errcode='42501'; end if;
  if not exists(select 1 from public.conversations where id=v_cid and type='group') then raise exception 'not_group'; end if;
  if exists(select 1 from public.conversations where id=v_cid and created_by=p_user_id) then raise exception 'cannot_remove_owner'; end if;
  delete from public.conversation_members where conversation_id=v_cid and user_id=p_user_id;
  return found;
end $$;

create or replace function public.get_conversation_permission_matrix(p_conversation_id uuid)
returns table(role text,permission_key text,enabled boolean)
language plpgsql stable security definer set search_path=''
as $$
declare v_type text;
begin
  if not public.has_conversation_permission(p_conversation_id,'edit_group_info',auth.uid()) then raise exception 'permission_denied' using errcode='42501'; end if;
  select c.type into v_type from public.conversations c where c.id=p_conversation_id;
  return query select rp.role,rp.permission_key,rp.enabled
    from public.conversation_role_permissions rp
    where rp.conversation_id=p_conversation_id
      and (case when v_type='group' then rp.role in ('admin','moderator','member') else rp.role in ('admin','moderator','subscriber') end)
    order by case rp.role when 'admin' then 1 when 'moderator' then 2 else 3 end,rp.permission_key;
end $$;

create or replace function public.seed_conversation_role_permissions()
returns trigger language plpgsql security definer set search_path=''
as $$
declare r text; p text; v boolean;
begin
  if new.type not in ('group','channel') then return new; end if;
  for r in select unnest(case when new.type='group' then array['owner','admin','moderator','member'] else array['owner','admin','moderator','subscriber'] end) loop
    for p in select unnest(array['send_messages','add_members','remove_members','create_invite_link','revoke_invite_link','pin_messages','delete_messages','edit_group_info','mention_all','mute_members','approve_join']) loop
      v:=case when r='owner' then true
        when r='admin' then true
        when new.type='group' and r='moderator' then p in ('send_messages','pin_messages','delete_messages','mention_all','mute_members')
        when new.type='group' and r='member' then p='send_messages'
        else false end;
      insert into public.conversation_role_permissions(conversation_id,role,permission_key,enabled)
      values(new.id,r,p,v) on conflict do nothing;
    end loop;
  end loop;
  return new;
end $$;
drop trigger if exists conversations_seed_role_permissions on public.conversations;
create trigger conversations_seed_role_permissions after insert on public.conversations
for each row execute function public.seed_conversation_role_permissions();

revoke all on function public.add_group_members(uuid,uuid[]),public.add_channel_subscribers(uuid,uuid[]),
  public.remove_group_member(uuid,uuid),public.get_conversation_permission_matrix(uuid),
  public.seed_conversation_role_permissions() from public,anon;
grant execute on function public.add_group_members(uuid,uuid[]),public.add_channel_subscribers(uuid,uuid[]),
  public.remove_group_member(uuid,uuid),public.get_conversation_permission_matrix(uuid) to authenticated;


-- Enforce non-send permissions at the database boundary as well.
create or replace function private.enforce_group_channel_message_permission()
returns trigger language plpgsql security definer set search_path=''
as $$
declare v_type text;
begin
  select c.type into v_type from public.conversations c where c.id=new.conversation_id;
  if v_type='channel' and not public.has_conversation_permission(new.conversation_id,'send_messages',new.sender_id) then
    raise exception 'channel_admins_only' using errcode='42501';
  end if;
  if v_type='group' and not public.has_conversation_permission(new.conversation_id,'send_messages',new.sender_id) then
    raise exception 'group_send_permission_denied' using errcode='42501';
  end if;
  if v_type='group' and coalesce(new.body,'') ~* '(^|[[:space:]])@(all|everyone)([[:space:]]|$)'
     and not public.has_conversation_permission(new.conversation_id,'mention_all',new.sender_id) then
    raise exception 'mention_all_permission_denied' using errcode='42501';
  end if;
  return new;
end $$;

create or replace function private.enforce_message_update_delete_permission()
returns trigger language plpgsql security definer set search_path=''
as $$
declare v_conversation_id uuid; v_sender_id uuid;
begin
  v_conversation_id:=old.conversation_id;
  v_sender_id:=old.sender_id;
  if tg_op='DELETE' then
    if v_sender_id<>auth.uid() and not public.has_conversation_permission(v_conversation_id,'delete_messages',auth.uid()) then
      raise exception 'delete_message_permission_denied' using errcode='42501';
    end if;
    return old;
  end if;
  if (new.deleted_at is distinct from old.deleted_at or new.body is distinct from old.body)
     and v_sender_id<>auth.uid()
     and not public.has_conversation_permission(v_conversation_id,'delete_messages',auth.uid()) then
    raise exception 'edit_or_delete_message_permission_denied' using errcode='42501';
  end if;
  return new;
end $$;

drop trigger if exists messages_enforce_update_delete_permission on public.messages;
create trigger messages_enforce_update_delete_permission
before update or delete on public.messages
for each row execute function private.enforce_message_update_delete_permission();

create or replace function private.enforce_conversation_info_permission()
returns trigger language plpgsql security definer set search_path=''
as $$
begin
  if (new.title is distinct from old.title
      or new.description is distinct from old.description
      or new.username is distinct from old.username
      or new.avatar_url is distinct from old.avatar_url
      or new.is_public is distinct from old.is_public)
     and not public.has_conversation_permission(old.id,'edit_group_info',auth.uid()) then
    raise exception 'edit_conversation_info_permission_denied' using errcode='42501';
  end if;
  return new;
end $$;

drop trigger if exists conversations_enforce_info_permission on public.conversations;
create trigger conversations_enforce_info_permission
before update on public.conversations
for each row execute function private.enforce_conversation_info_permission();

create or replace function private.enforce_group_pin_permission()
returns trigger language plpgsql security definer set search_path=''
as $$
declare v_cid uuid;
begin
  v_cid:=case when tg_op='DELETE' then old.conversation_id else new.conversation_id end;
  if not public.has_conversation_permission(v_cid,'pin_messages',auth.uid()) then
    raise exception 'pin_message_permission_denied' using errcode='42501';
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end $$;

drop trigger if exists group_pinned_messages_permission on public.group_pinned_messages;
create trigger group_pinned_messages_permission
before insert or delete on public.group_pinned_messages
for each row execute function private.enforce_group_pin_permission();

create or replace function private.enforce_group_ban_permission()
returns trigger language plpgsql security definer set search_path=''
as $$
declare v_cid uuid;
begin
  v_cid:=case when tg_op='DELETE' then old.conversation_id else new.conversation_id end;
  if not public.has_conversation_permission(v_cid,'mute_members',auth.uid()) then
    raise exception 'mute_member_permission_denied' using errcode='42501';
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end $$;

drop trigger if exists group_banned_members_permission on public.group_banned_members;
create trigger group_banned_members_permission
before insert or update or delete on public.group_banned_members
for each row execute function private.enforce_group_ban_permission();

revoke all on function private.enforce_message_update_delete_permission(),
  private.enforce_conversation_info_permission(),private.enforce_group_pin_permission(),
  private.enforce_group_ban_permission() from public,anon,authenticated;


create or replace function private.enforce_conversation_membership_mutations()
returns trigger language plpgsql security definer set search_path=''
as $$
declare v_cid uuid; v_target uuid; v_type text; v_owner uuid;
begin
  if tg_op='INSERT' then v_cid:=new.conversation_id; v_target:=new.user_id;
  else v_cid:=old.conversation_id; v_target:=old.user_id; end if;
  select c.type,c.created_by into v_type,v_owner from public.conversations c where c.id=v_cid;
  if v_type not in ('group','channel') then
    if tg_op='DELETE' then return old; else return new; end if;
  end if;
  if tg_op='INSERT' then
    if v_target<>auth.uid()
       and not public.has_conversation_permission(v_cid,'add_members',auth.uid())
       and not public.has_conversation_permission(v_cid,'approve_join',auth.uid()) then
      raise exception 'add_member_permission_denied' using errcode='42501';
    end if;
    return new;
  end if;
  if v_target=v_owner then raise exception 'owner_must_transfer_ownership' using errcode='42501'; end if;
  if v_target<>auth.uid() and not public.has_conversation_permission(v_cid,'remove_members',auth.uid()) then
    raise exception 'remove_member_permission_denied' using errcode='42501';
  end if;
  return old;
end $$;

drop trigger if exists conversation_members_permission_guard on public.conversation_members;
create trigger conversation_members_permission_guard
before insert or delete on public.conversation_members
for each row execute function private.enforce_conversation_membership_mutations();

create or replace function private.enforce_conversation_admin_roster()
returns trigger language plpgsql security definer set search_path=''
as $$
declare v_cid uuid; v_owner uuid;
begin
  v_cid:=case when tg_op='DELETE' then old.conversation_id else new.conversation_id end;
  select c.created_by into v_owner from public.conversations c where c.id=v_cid;
  if auth.uid() is distinct from v_owner then
    raise exception 'only_conversation_owner_can_change_admin_roster' using errcode='42501';
  end if;
  if tg_op='DELETE' then return old; end if;
  if new.role='owner' and new.user_id is distinct from v_owner then
    raise exception 'owner_role_must_match_conversation_owner' using errcode='42501';
  end if;
  return new;
end $$;

drop trigger if exists conversation_admins_owner_guard on public.conversation_admins;
create trigger conversation_admins_owner_guard
before insert or update or delete on public.conversation_admins
for each row execute function private.enforce_conversation_admin_roster();

revoke all on function private.enforce_conversation_membership_mutations(),
  private.enforce_conversation_admin_roster() from public,anon,authenticated;


-- These guards must not change direct-message membership or profile-title behavior.
create or replace function private.enforce_conversation_membership_mutations()
returns trigger language plpgsql security definer set search_path=''
as $$
declare v_cid uuid; v_target uuid; v_type text;
begin
  if tg_op='INSERT' then v_cid:=new.conversation_id; v_target:=new.user_id;
  else v_cid:=old.conversation_id; v_target:=old.user_id; end if;
  select c.type into v_type from public.conversations c where c.id=v_cid;
  if v_type not in ('group','channel') then
    if tg_op='DELETE' then return old; else return new; end if;
  end if;
  if tg_op='INSERT' then
    if v_target<>auth.uid() and not public.has_conversation_permission(v_cid,'add_members',auth.uid()) then
      raise exception 'add_member_permission_denied' using errcode='42501';
    end if;
    return new;
  end if;
  if v_target<>auth.uid() and not public.has_conversation_permission(v_cid,'remove_members',auth.uid()) then
    raise exception 'remove_member_permission_denied' using errcode='42501';
  end if;
  return old;
end $$;

create or replace function private.enforce_conversation_info_permission()
returns trigger language plpgsql security definer set search_path=''
as $$
declare v_type text;
begin
  select c.type into v_type from public.conversations c where c.id=old.id;
  if v_type not in ('group','channel') then return new; end if;
  if (new.title is distinct from old.title
      or new.description is distinct from old.description
      or new.username is distinct from old.username
      or new.avatar_url is distinct from old.avatar_url
      or new.is_public is distinct from old.is_public)
     and not public.has_conversation_permission(old.id,'edit_group_info',auth.uid()) then
    raise exception 'edit_conversation_info_permission_denied' using errcode='42501';
  end if;
  return new;
end $$;


create or replace function public.list_conversation_join_requests(p_conversation_id uuid)
returns table(id uuid,user_id uuid,created_at timestamptz)
language plpgsql stable security definer set search_path=''
as $$
begin
  if not public.has_conversation_permission(p_conversation_id,'approve_join',auth.uid()) then
    raise exception 'permission_denied' using errcode='42501';
  end if;
  return query select r.id,r.user_id,r.created_at
    from public.conversation_join_requests r
    where r.conversation_id=p_conversation_id and r.status='pending'
    order by r.created_at asc;
end $$;
revoke all on function public.list_conversation_join_requests(uuid) from public,anon;
grant execute on function public.list_conversation_join_requests(uuid) to authenticated;


create or replace function private.audit_conversation_membership_change()
returns trigger language plpgsql security definer set search_path=''
as $$
declare v_cid uuid; v_user uuid; v_type text; v_action text;
begin
  if tg_op='INSERT' then v_cid:=new.conversation_id; v_user:=new.user_id;
  else v_cid:=old.conversation_id; v_user:=old.user_id; end if;
  select c.type into v_type from public.conversations c where c.id=v_cid;
  if v_type in ('group','channel') then
    if tg_op='INSERT' then v_action:='member_added';
    elsif v_user=auth.uid() then v_action:='member_left';
    else v_action:='member_removed'; end if;
    insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id)
    values(v_cid,auth.uid(),v_action,v_user);
  end if;
  if tg_op='DELETE' then return old; else return new; end if;
end $$;

drop trigger if exists conversation_members_audit_log on public.conversation_members;
create trigger conversation_members_audit_log
after insert or delete on public.conversation_members
for each row execute function private.audit_conversation_membership_change();
revoke all on function private.audit_conversation_membership_change() from public,anon,authenticated;


create or replace function public.search_conversation_member_candidates(p_conversation_id uuid,p_query text)
returns table(id uuid,display_name text,username text,avatar_url text)
language plpgsql stable security definer set search_path=''
as $$
declare v_query text:=trim(coalesce(p_query,'')); v_phone text;
begin
  if length(v_query)<2 then return; end if;
  if not public.has_conversation_permission(p_conversation_id,'add_members',auth.uid()) then
    raise exception 'permission_denied' using errcode='42501';
  end if;
  v_phone:=regexp_replace(v_query,'[^0-9+]','','g');
  return query
    select p.id,p.display_name,p.username,p.avatar_url
    from public.profiles p
    left join auth.users u on u.id=p.id
    where p.id<>auth.uid()
      and not exists(select 1 from public.conversation_members cm where cm.conversation_id=p_conversation_id and cm.user_id=p.id)
      and (
        coalesce(p.username,'') ilike '%'||v_query||'%'
        or coalesce(p.display_name,'') ilike '%'||v_query||'%'
        or (length(v_phone)>=6 and regexp_replace(coalesce(u.phone,''),'[^0-9+]','','g')=v_phone)
      )
    order by case when coalesce(p.username,'') ilike v_query then 0 else 1 end,
             coalesce(p.display_name,p.username,'')
    limit 50;
end $$;
revoke all on function public.search_conversation_member_candidates(uuid,text) from public,anon;
grant execute on function public.search_conversation_member_candidates(uuid,text) to authenticated;
