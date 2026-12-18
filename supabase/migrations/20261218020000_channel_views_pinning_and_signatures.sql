begin;

-- Additive channel metadata. Existing conversations/messages and offline IDs remain untouched.
alter table public.conversations
  add column if not exists channel_signature_enabled boolean not null default false,
  add column if not exists pinned_message_id uuid;

create unique index if not exists conversations_channel_username_unique
  on public.conversations (lower(username))
  where type='channel' and username is not null and btrim(username)<>'';

create index if not exists messages_channel_lookup_idx
  on public.messages (conversation_id, created_at desc)
  where deleted_at is null;

alter table public.conversations
  drop constraint if exists conversations_pinned_message_id_fkey;
alter table public.conversations
  add constraint conversations_pinned_message_id_fkey
  foreign key (pinned_message_id) references public.messages(id)
  on delete set null;

create table if not exists public.channel_message_views (
  message_id uuid not null references public.messages(id) on delete cascade,
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  viewed_at timestamptz not null default now(),
  primary key (message_id,user_id)
);

create index if not exists channel_message_views_conversation_idx
  on public.channel_message_views(conversation_id,message_id);

alter table public.channel_message_views enable row level security;

drop policy if exists channel_message_views_select_managers on public.channel_message_views;
create policy channel_message_views_select_managers
  on public.channel_message_views
  for select to authenticated
  using (
    public.conversation_actor_role(conversation_id,(select auth.uid())) in ('owner','admin')
  );

revoke all on public.channel_message_views from anon, authenticated;
grant select on public.channel_message_views to authenticated;

create or replace function public.get_channel_subscriber_count(p_conversation_id uuid)
returns bigint
language plpgsql
stable
security definer
set search_path=''
as $$
declare v_owner uuid; v_is_public boolean; v_count bigint;
begin
  if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  select c.created_by,c.is_public into v_owner,v_is_public
  from public.conversations c where c.id=p_conversation_id and c.type='channel';
  if not found then raise exception 'not_channel'; end if;
  if not coalesce(v_is_public,false)
     and public.conversation_actor_role(p_conversation_id,auth.uid()) is null then
    raise exception using errcode='42501',message='channel_membership_required';
  end if;
  select count(*) into v_count
  from public.conversation_members cm
  where cm.conversation_id=p_conversation_id
    and cm.role in ('subscriber','member')
    and cm.user_id<>v_owner
    and not exists (
      select 1 from public.conversation_admins ca
      where ca.conversation_id=p_conversation_id
        and ca.user_id=cm.user_id
        and ca.role in ('owner','admin','publisher','moderator')
    );
  return coalesce(v_count,0);
end;
$$;

create or replace function public.record_channel_message_view(p_message_id uuid)
returns bigint
language plpgsql
security definer
set search_path=''
as $$
declare v_conversation_id uuid; v_role text; v_count bigint;
begin
  if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  select m.conversation_id into v_conversation_id
  from public.messages m
  join public.conversations c on c.id=m.conversation_id and c.type='channel'
  where m.id=p_message_id and m.deleted_at is null;
  if v_conversation_id is null then raise exception 'channel_message_not_found'; end if;
  v_role:=public.conversation_actor_role(v_conversation_id,auth.uid());
  if v_role is null then raise exception using errcode='42501',message='channel_membership_required'; end if;
  insert into public.channel_message_views(message_id,conversation_id,user_id)
  values(p_message_id,v_conversation_id,auth.uid())
  on conflict(message_id,user_id) do nothing;
  select count(*) into v_count from public.channel_message_views
  where message_id=p_message_id;
  return coalesce(v_count,0);
end;
$$;

create or replace function public.get_channel_message_view_count(p_message_id uuid)
returns bigint
language plpgsql
stable
security definer
set search_path=''
as $$
declare v_conversation_id uuid; v_count bigint;
begin
  if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  select m.conversation_id into v_conversation_id
  from public.messages m
  join public.conversations c on c.id=m.conversation_id and c.type='channel'
  where m.id=p_message_id;
  if v_conversation_id is null then raise exception 'channel_message_not_found'; end if;
  if public.conversation_actor_role(v_conversation_id,auth.uid()) not in ('owner','admin') then
    raise exception using errcode='42501',message='channel_admin_only';
  end if;
  select count(*) into v_count from public.channel_message_views where message_id=p_message_id;
  return coalesce(v_count,0);
end;
$$;

create or replace function public.pin_channel_message(p_conversation_id uuid,p_message_id uuid)
returns void
language plpgsql
security definer
set search_path=''
as $$
declare v_role text;
begin
  if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  v_role:=public.conversation_actor_role(p_conversation_id,auth.uid());
  if v_role not in ('owner','admin')
     or not public.has_conversation_permission(p_conversation_id,'pin_messages',auth.uid()) then
    raise exception using errcode='42501',message='pin_message_not_permitted';
  end if;
  if not exists(select 1 from public.conversations where id=p_conversation_id and type='channel') then
    raise exception 'not_channel';
  end if;
  if not exists(select 1 from public.messages where id=p_message_id
    and conversation_id=p_conversation_id and deleted_at is null) then
    raise exception 'channel_message_not_found';
  end if;
  update public.conversations set pinned_message_id=p_message_id
  where id=p_conversation_id and pinned_message_id is distinct from p_message_id;
  if found then
    insert into public.group_audit_logs(conversation_id,actor_id,action,details)
    values(p_conversation_id,auth.uid(),'channel_message_pinned',jsonb_build_object('message_id',p_message_id));
  end if;
end;
$$;

create or replace function public.unpin_channel_message(p_conversation_id uuid)
returns void
language plpgsql
security definer
set search_path=''
as $$
declare v_role text; v_old_message uuid;
begin
  if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  v_role:=public.conversation_actor_role(p_conversation_id,auth.uid());
  if v_role not in ('owner','admin')
     or not public.has_conversation_permission(p_conversation_id,'pin_messages',auth.uid()) then
    raise exception using errcode='42501',message='unpin_message_not_permitted';
  end if;
  select pinned_message_id into v_old_message
  from public.conversations where id=p_conversation_id and type='channel' for update;
  if v_old_message is not null then
    update public.conversations set pinned_message_id=null where id=p_conversation_id;
    insert into public.group_audit_logs(conversation_id,actor_id,action,details)
    values(p_conversation_id,auth.uid(),'channel_message_unpinned',jsonb_build_object('message_id',v_old_message));
  end if;
end;
$$;

create or replace function public.update_channel_signature_setting(
  p_conversation_id uuid,p_enabled boolean
) returns void
language plpgsql
security definer
set search_path=''
as $$
declare v_role text; v_old boolean;
begin
  if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  v_role:=public.conversation_actor_role(p_conversation_id,auth.uid());
  if v_role not in ('owner','admin')
     or not public.has_conversation_permission(p_conversation_id,'edit_group_info',auth.uid()) then
    raise exception using errcode='42501',message='channel_settings_not_permitted';
  end if;
  select channel_signature_enabled into v_old from public.conversations
  where id=p_conversation_id and type='channel' for update;
  if not found then raise exception 'not_channel'; end if;
  update public.conversations set channel_signature_enabled=coalesce(p_enabled,false)
  where id=p_conversation_id and channel_signature_enabled is distinct from coalesce(p_enabled,false);
  if found then
    insert into public.group_audit_logs(conversation_id,actor_id,action,details)
    values(p_conversation_id,auth.uid(),'channel_signature_setting_updated',
      jsonb_build_object('enabled',coalesce(p_enabled,false)));
  end if;
end;
$$;

revoke all on function public.get_channel_subscriber_count(uuid) from public,anon;
revoke all on function public.record_channel_message_view(uuid) from public,anon;
revoke all on function public.get_channel_message_view_count(uuid) from public,anon;
revoke all on function public.pin_channel_message(uuid,uuid) from public,anon;
revoke all on function public.unpin_channel_message(uuid) from public,anon;
revoke all on function public.update_channel_signature_setting(uuid,boolean) from public,anon;
grant execute on function public.get_channel_subscriber_count(uuid) to authenticated;
grant execute on function public.record_channel_message_view(uuid) to authenticated;
grant execute on function public.get_channel_message_view_count(uuid) to authenticated;
grant execute on function public.pin_channel_message(uuid,uuid) to authenticated;
grant execute on function public.unpin_channel_message(uuid) to authenticated;
grant execute on function public.update_channel_signature_setting(uuid,boolean) to authenticated;

commit;
