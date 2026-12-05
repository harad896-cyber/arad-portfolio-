begin;

-- Role constraints: preserve all legacy rows and add the distinct channel publisher role.
alter table public.conversation_admins drop constraint if exists conversation_admins_role_check;
alter table public.conversation_admins add constraint conversation_admins_role_check
  check (role in ('owner','admin','moderator','publisher'));
alter table public.conversation_role_permissions drop constraint if exists conversation_role_permissions_role_check;
alter table public.conversation_role_permissions add constraint conversation_role_permissions_role_check
  check (role in ('owner','admin','moderator','publisher','member','subscriber'));
alter table public.conversation_role_permissions drop constraint if exists conversation_role_permissions_permission_key_check;
alter table public.conversation_role_permissions add constraint conversation_role_permissions_permission_key_check
  check (permission_key in ('send_messages','send_media','send_stickers','send_stickers_gifs',
    'add_members','remove_member','remove_members','create_invite_link','revoke_invite_link',
    'pin_messages','delete_others_messages','delete_messages','edit_own_message','edit_group_info',
    'edit_channel_info','mention_all','mute_member','mute_members','ban_members','change_role',
    'approve_join','lock_group','delete_group','leave_group','add_admin','remove_admin',
    'mute_channel','react','comment','toggle_comments','cross_post','delete_channel','view_members'));

-- Independent settings for groups and channels.
create table if not exists public.group_settings (
  id uuid primary key default gen_random_uuid(),
  chat_id uuid not null references public.conversations(id) on delete cascade,
  permission_code text not null,
  enabled boolean not null default true,
  set_by uuid references auth.users(id) on delete set null,
  updated_at timestamptz not null default now(),
  unique(chat_id,permission_code),
  check (permission_code in ('send_messages','send_media','send_stickers','add_members',
    'create_invite_link','revoke_invite_link','pin_messages','delete_others_messages',
    'edit_group_info','mention_all','mute_member','remove_member','change_role',
    'approve_join','lock_group','delete_group','leave_group'))
);
create table if not exists public.channel_settings (
  id uuid primary key default gen_random_uuid(),
  chat_id uuid not null references public.conversations(id) on delete cascade,
  permission_code text not null,
  enabled boolean not null default true,
  set_by uuid references auth.users(id) on delete set null,
  updated_at timestamptz not null default now(),
  unique(chat_id,permission_code),
  check (permission_code in ('send_messages','send_media','edit_own_message',
    'delete_others_messages','add_admin','remove_admin','edit_channel_info',
    'create_invite_link','revoke_invite_link','pin_messages','mute_channel',
    'react','comment','toggle_comments','cross_post','delete_channel','leave_channel'))
);
alter table public.group_settings enable row level security;
alter table public.channel_settings enable row level security;
drop policy if exists group_settings_read_members on public.group_settings;
create policy group_settings_read_members on public.group_settings for select to authenticated
  using (public.conversation_actor_role(chat_id,auth.uid()) is not null);
drop policy if exists channel_settings_read_members on public.channel_settings;
create policy channel_settings_read_members on public.channel_settings for select to authenticated
  using (public.conversation_actor_role(chat_id,auth.uid()) is not null);
revoke insert,update,delete on public.group_settings,public.channel_settings from anon,authenticated;
grant select on public.group_settings,public.channel_settings to authenticated;

-- Unified audit contract; legacy audit tables remain untouched.
create table if not exists public.conversation_action_audit (
  id bigint generated always as identity primary key,
  conversation_id uuid references public.conversations(id) on delete set null,
  user_id uuid references auth.users(id) on delete set null,
  action text not null,
  target text,
  "timestamp" timestamptz not null default now(),
  result text not null default 'success',
  details jsonb not null default '{}'::jsonb
);
create index if not exists conversation_action_audit_chat_time_idx
  on public.conversation_action_audit(conversation_id,"timestamp" desc);
alter table public.conversation_action_audit enable row level security;
drop policy if exists conversation_action_audit_read_staff on public.conversation_action_audit;
create policy conversation_action_audit_read_staff on public.conversation_action_audit
 for select to authenticated using (public.conversation_actor_role(conversation_id,auth.uid()) in ('owner','admin'));
revoke insert,update,delete on public.conversation_action_audit from anon,authenticated;
grant select on public.conversation_action_audit to authenticated;

create or replace function private.write_conversation_action_audit(
 p_chat uuid,p_user uuid,p_action text,p_target text,p_result text default 'success',p_details jsonb default '{}'::jsonb
) returns void language sql security definer set search_path=''
as $$
 insert into public.conversation_action_audit(conversation_id,user_id,action,target,result,details)
 values(p_chat,p_user,p_action,p_target,coalesce(p_result,'success'),coalesce(p_details,'{}'::jsonb));
$$;

create or replace function private.audit_permission_mutation()
returns trigger language plpgsql security definer set search_path=''
as $$
declare v_chat uuid; v_user uuid; v_action text; v_target text; v_details jsonb:='{}'::jsonb;
begin
 if tg_table_name='conversation_admins' then
   v_chat:=coalesce(new.conversation_id,old.conversation_id);
   v_user:=auth.uid();
   v_action:=case when tg_op='INSERT' then 'staff_role_added' when tg_op='DELETE' then 'staff_role_removed' else 'staff_role_changed' end;
   v_target:=coalesce(new.user_id,old.user_id)::text;
   v_details:=jsonb_build_object('old_role',case when tg_op='INSERT' then null else old.role end,
                                 'new_role',case when tg_op='DELETE' then null else new.role end);
 elsif tg_table_name='conversation_members' then
   v_chat:=coalesce(new.conversation_id,old.conversation_id);
   v_user:=auth.uid();
   v_action:=case when tg_op='INSERT' then 'member_added' when tg_op='DELETE' then 'member_removed' else 'member_role_changed' end;
   v_target:=coalesce(new.user_id,old.user_id)::text;
 elsif tg_table_name='conversation_invite_links' then
   v_chat:=coalesce(new.conversation_id,old.conversation_id);
   v_user:=coalesce(auth.uid(),case when tg_op='INSERT' then new.created_by else null end);
   v_action:=case when tg_op='INSERT' then 'invite_created'
     when tg_op='UPDATE' and old.revoked_at is null and new.revoked_at is not null then 'invite_revoked' else 'invite_changed' end;
   v_target:=coalesce(new.id,old.id)::text;
 elsif tg_table_name in ('group_settings','channel_settings') then
   v_chat:=coalesce(new.chat_id,old.chat_id);
   v_user:=coalesce(auth.uid(),case when tg_op='INSERT' then new.set_by else null end);
   v_action:=case when tg_table_name='group_settings' then 'group_permission_setting_changed' else 'channel_permission_setting_changed' end;
   v_target:=coalesce(new.permission_code,old.permission_code);
   v_details:=jsonb_build_object('old_enabled',case when tg_op='INSERT' then null else old.enabled end,
                                 'new_enabled',case when tg_op='DELETE' then null else new.enabled end);
 elsif tg_table_name='conversations' then
   v_chat:=coalesce(new.id,old.id); v_user:=auth.uid(); v_action:='group_posting_lock_changed'; v_target:=v_chat::text;
   v_details:=jsonb_build_object('old_text',old.group_allow_member_text,'new_text',new.group_allow_member_text,
    'old_media',old.group_allow_member_media,'new_media',new.group_allow_member_media,
    'old_stickers',old.group_allow_member_stickers_gifs,'new_stickers',new.group_allow_member_stickers_gifs,
    'old_only_admins',old.only_admins_can_post,'new_only_admins',new.only_admins_can_post);
 end if;
 perform private.write_conversation_action_audit(v_chat,v_user,v_action,v_target,'success',v_details);
 if tg_op='DELETE' then return old; end if;
 return new;
end;
$$;
drop trigger if exists audit_admin_role_changes on public.conversation_admins;
create trigger audit_admin_role_changes after insert or update or delete on public.conversation_admins
 for each row execute function private.audit_permission_mutation();
drop trigger if exists audit_member_changes on public.conversation_members;
create trigger audit_member_changes after insert or update or delete on public.conversation_members
 for each row execute function private.audit_permission_mutation();
drop trigger if exists audit_invite_changes on public.conversation_invite_links;
create trigger audit_invite_changes after insert or update on public.conversation_invite_links
 for each row execute function private.audit_permission_mutation();
drop trigger if exists audit_group_settings_changes on public.group_settings;
create trigger audit_group_settings_changes after insert or update or delete on public.group_settings
 for each row execute function private.audit_permission_mutation();
drop trigger if exists audit_channel_settings_changes on public.channel_settings;
create trigger audit_channel_settings_changes after insert or update or delete on public.channel_settings
 for each row execute function private.audit_permission_mutation();
drop trigger if exists audit_group_lock_changes on public.conversations;
create trigger audit_group_lock_changes after update of group_allow_member_text,group_allow_member_media,
 group_allow_member_stickers_gifs,only_admins_can_post on public.conversations
 for each row when (old.group_allow_member_text is distinct from new.group_allow_member_text or
 old.group_allow_member_media is distinct from new.group_allow_member_media or
 old.group_allow_member_stickers_gifs is distinct from new.group_allow_member_stickers_gifs or
 old.only_admins_can_post is distinct from new.only_admins_can_post)
 execute function private.audit_permission_mutation();

-- Role resolver preserves legacy moderator rows and recognizes publisher in channels.
create or replace function public.conversation_actor_role(p_conversation_id uuid,p_user_id uuid default auth.uid())
returns text language plpgsql stable security definer set search_path=''
as $$
declare v_type text; v_owner uuid; v_role text;
begin
 if p_user_id is null then return null; end if;
 select type,created_by into v_type,v_owner from public.conversations where id=p_conversation_id;
 if not found or v_type not in ('group','channel') then return null; end if;
 if v_owner=p_user_id then return 'owner'; end if;
 if exists(select 1 from public.group_banned_members where conversation_id=p_conversation_id and user_id=p_user_id) then return null; end if;
 select role into v_role from public.conversation_admins where conversation_id=p_conversation_id and user_id=p_user_id limit 1;
 if v_type='channel' and v_role in ('admin','publisher','moderator') then return v_role; end if;
 if v_type='group' and v_role in ('admin','moderator') then return v_role; end if;
 select role into v_role from public.conversation_members where conversation_id=p_conversation_id and user_id=p_user_id limit 1;
 if v_type='channel' and v_role in ('member','subscriber') then return 'subscriber'; end if;
 if v_type='group' and v_role='member' then return 'member'; end if;
 return null;
end;
$$;

create or replace function private.default_role_permission(
 p_type text,p_role text,p_permission text,p_settings public.conversation_settings
) returns boolean language plpgsql immutable set search_path=''
as $$
begin
 if p_role='owner' then return true; end if;
 if p_type='channel' then
   if p_permission in ('send_messages','send_media','send_stickers_gifs','send_stickers','edit_own_message')
     then return p_role in ('admin','publisher','moderator'); end if;
   if p_permission in ('add_members','remove_members','create_invite_link','revoke_invite_link','pin_messages',
     'delete_messages','delete_others_messages','edit_group_info','edit_channel_info','approve_join','toggle_comments')
     then return p_role='admin'; end if;
   if p_permission='view_members' then return p_role in ('admin','publisher','moderator','subscriber'); end if;
   if p_permission='react' then
     if not coalesce(p_settings.allow_reactions,false) or p_settings.who_can_react='owner_only' then return false; end if;
     if p_settings.who_can_react='admins_only' then return p_role='admin'; end if;
     return p_role in ('admin','publisher','moderator','subscriber');
   end if;
   if p_permission='comment' then
     if not coalesce(p_settings.comments_enabled,false) or p_settings.who_can_comment='owner_only' then return false; end if;
     if p_settings.who_can_comment='admins_only' then return p_role='admin'; end if;
     return p_role in ('admin','publisher','moderator','subscriber');
   end if;
   return false;
 end if;
 if p_type='group' then
   if p_role='admin' then return true; end if;
   if p_permission in ('send_messages','send_media','send_stickers_gifs','send_stickers')
     then return p_settings.who_can_send_messages='all_members'; end if;
   if p_permission='add_members' then return p_settings.who_can_add_members='all_members'; end if;
   if p_permission='create_invite_link' then return p_settings.who_can_create_invite_link='all_members'; end if;
   if p_permission='pin_messages' then return p_settings.who_can_pin='all_members'; end if;
   if p_permission='edit_group_info' then return p_settings.who_can_edit_info='all_members'; end if;
   if p_permission='view_members' then return true; end if;
   if p_permission='react' then
     if not coalesce(p_settings.allow_reactions,false) or p_settings.who_can_react='owner_only' then return false; end if;
     if p_settings.who_can_react='admins_only' then return false; end if;
     return true;
   end if;
 end if;
 return false;
end;
$$;

-- Canonical server permission gate. Role grants and per-chat switches are both enforced.
create or replace function public.has_conversation_permission(
 p_conversation_id uuid,p_permission text,p_user_id uuid default auth.uid()
) returns boolean language plpgsql stable security definer set search_path='public','private'
as $$
declare v_type text; v_role text; v_mode text; v_settings public.conversation_settings%rowtype;
 v_enabled boolean; v_enum public.conversation_permission_v2;
begin
 if p_user_id is null then return false; end if;
 v_role:=public.conversation_actor_role(p_conversation_id,p_user_id);
 if v_role is null then return false; end if;
 select type,channel_mode into v_type,v_mode from public.conversations where id=p_conversation_id;
 if v_type not in ('group','channel') then return false; end if;

 if v_type='group' then
   if v_role not in ('owner','admin','member','moderator') then return false; end if;
   if p_permission in ('create_invite_link','revoke_invite_link','change_role','delete_group','lock_group')
     and v_role not in ('owner','admin') then return false; end if;
   if p_permission in ('remove_member','remove_members','ban_members','mute_member','mute_members',
     'delete_others_messages','delete_messages','mention_all','approve_join')
     and v_role not in ('owner','admin','moderator') then return false; end if;
 else
   if v_role not in ('owner','admin','publisher','moderator','subscriber') then return false; end if;
   if p_permission in ('send_messages','send_media','send_stickers','send_stickers_gifs','edit_own_message')
     and v_role not in ('owner','admin','publisher','moderator') then return false; end if;
   if p_permission in ('add_admin','remove_admin','cross_post','delete_channel') and v_role<>'owner' then return false; end if;
   if p_permission in ('create_invite_link','revoke_invite_link','pin_messages','delete_others_messages',
     'delete_messages','toggle_comments','edit_channel_info','edit_group_info','add_members','remove_members')
     and v_role not in ('owner','admin') then return false; end if;
   if p_permission in ('send_messages','send_media','send_stickers','send_stickers_gifs') and v_role='subscriber' then return false; end if;
   if p_permission='comment' and coalesce(v_mode,'one_way')<>'two_way' then return false; end if;
 end if;

 if v_type='group' then
   select enabled into v_enabled from public.group_settings where chat_id=p_conversation_id and permission_code=p_permission;
 else
   select enabled into v_enabled from public.channel_settings where chat_id=p_conversation_id and permission_code=p_permission;
 end if;
 if found and not coalesce(v_enabled,false) then return false; end if;

 select * into v_settings from public.conversation_settings where conversation_id=p_conversation_id;
 if not found then return false; end if;

 if p_permission in ('change_role','lock_group','delete_group') then
   return v_role='owner' or (v_type='group' and v_role='admin');
 end if;
 if p_permission in ('add_admin','remove_admin','cross_post','delete_channel') then return v_role='owner'; end if;
 if p_permission='toggle_comments' then return v_type='channel' and v_role in ('owner','admin'); end if;
 if p_permission='mute_channel' then return v_type='channel'; end if;
 if p_permission in ('leave_group','leave_channel') then return true; end if;
 if p_permission='approve_join' then return v_role in ('owner','admin'); end if;
 if p_permission='mention_all' then return v_type='group' and v_role in ('owner','admin','moderator'); end if;
 if p_permission='send_stickers' then p_permission:='send_stickers_gifs'; end if;
 if p_permission='delete_others_messages' then p_permission:='delete_messages'; end if;
 if p_permission='mute_member' then p_permission:='mute_members'; end if;
 if p_permission='remove_member' then p_permission:='remove_members'; end if;
 if p_permission='edit_channel_info' then p_permission:='edit_group_info'; end if;
 if p_permission='react' and not coalesce(v_settings.allow_reactions,false) then return false; end if;
 if p_permission='comment' and (v_type<>'channel' or not coalesce(v_settings.comments_enabled,false)) then return false; end if;

 select enabled into v_enabled from public.conversation_role_permissions
  where conversation_id=p_conversation_id and role=v_role and permission_key=p_permission;
 if found then return coalesce(v_enabled,false); end if;

 v_enum:=case p_permission
  when 'send_messages' then 'SEND_MESSAGE'::public.conversation_permission_v2
  when 'send_media' then 'SEND_MEDIA'::public.conversation_permission_v2
  when 'add_members' then 'ADD_MEMBER'::public.conversation_permission_v2
  when 'create_invite_link' then 'CREATE_INVITE_LINK'::public.conversation_permission_v2
  when 'revoke_invite_link' then 'REVOKE_INVITE_LINK'::public.conversation_permission_v2
  when 'pin_messages' then 'PIN_MESSAGE'::public.conversation_permission_v2
  when 'delete_messages' then 'DELETE_ANY_MESSAGE'::public.conversation_permission_v2
  when 'edit_group_info' then 'EDIT_GROUP_INFO'::public.conversation_permission_v2
  when 'mute_members' then 'MUTE_MEMBER'::public.conversation_permission_v2
  when 'ban_members' then 'BAN_MEMBER'::public.conversation_permission_v2
  when 'view_members' then 'VIEW_MEMBERS'::public.conversation_permission_v2
  when 'react' then 'REACT'::public.conversation_permission_v2
  when 'comment' then 'COMMENT'::public.conversation_permission_v2
  else null end;
 if v_enum is not null then return private.has_conversation_permission(p_conversation_id,v_enum,p_user_id); end if;
 return private.default_role_permission(v_type,v_role,p_permission,v_settings);
end;
$$;

-- A channel is always publisher-posted, regardless of one-way/two-way mode.
create or replace function private.enforce_conversation_posting_rules()
returns trigger language plpgsql security definer set search_path=''
as $$
declare v_type text; v_role text; v_text boolean; v_media boolean; v_stickers boolean;
 v_kind text:=lower(coalesce(new.message_type,'text')); v_actor uuid:=auth.uid(); v_perm text;
begin
 if current_setting('request.jwt.claim.role',true)='service_role' then return new; end if;
 if v_actor is null or new.sender_id is distinct from v_actor then
   raise exception using errcode='42501',message='message_sender_mismatch';
 end if;
 select type,group_allow_member_text,group_allow_member_media,group_allow_member_stickers_gifs
 into v_type,v_text,v_media,v_stickers from public.conversations where id=new.conversation_id;
 if not found then raise exception using errcode='42501',message='conversation_not_found'; end if;
 if v_type in ('group','channel') then
   v_role:=public.conversation_actor_role(new.conversation_id,v_actor);
   if v_role is null then raise exception using errcode='42501',message='not_a_conversation_member'; end if;
   if v_kind in ('sticker','stickers','gif','giphy','animation') then v_perm:='send_stickers';
   elsif v_kind in ('image','photo','video','short_video','audio','voice','file','document','attachment') then v_perm:='send_media';
   else v_perm:='send_messages'; end if;
   if v_type='channel' then
     if v_role not in ('owner','admin','publisher','moderator') or
       not public.has_conversation_permission(new.conversation_id,v_perm,v_actor) then
       raise exception using errcode='42501',message='channel_publisher_only';
     end if;
   elsif v_role not in ('owner','admin') then
     if (v_perm='send_messages' and (not coalesce(v_text,true) or not public.has_conversation_permission(new.conversation_id,v_perm,v_actor))) or
        (v_perm='send_media' and (not coalesce(v_media,true) or not public.has_conversation_permission(new.conversation_id,v_perm,v_actor))) or
        (v_perm='send_stickers' and (not coalesce(v_stickers,true) or not public.has_conversation_permission(new.conversation_id,v_perm,v_actor))) then
       raise exception using errcode='42501',message='group_messages_locked';
     end if;
   end if;
 end if;
 return new;
end;
$$;

-- Comments are not channel posts. They use their own table and require a two-way channel.
create or replace function private.enforce_channel_comment_rules()
returns trigger language plpgsql security definer set search_path=''
as $$
declare v_mode text; v_enabled boolean; v_role text;
begin
 if current_setting('request.jwt.claim.role',true)='service_role' then return new; end if;
 if auth.uid() is null or new.user_id is distinct from auth.uid() then
   raise exception using errcode='42501',message='comment_user_mismatch';
 end if;
 select channel_mode into v_mode from public.conversations where id=new.conversation_id and type='channel';
 if not found or v_mode<>'two_way' then raise exception using errcode='42501',message='channel_comments_not_available'; end if;
 v_role:=public.conversation_actor_role(new.conversation_id,auth.uid());
 if v_role is null then raise exception using errcode='42501',message='not_a_channel_subscriber'; end if;
 select comments_enabled into v_enabled from public.conversation_settings where conversation_id=new.conversation_id;
 if not coalesce(v_enabled,false) or not public.has_conversation_permission(new.conversation_id,'comment',auth.uid()) then
   raise exception using errcode='42501',message='channel_comments_disabled';
 end if;
 return new;
end;
$$;
drop trigger if exists enforce_channel_comment_rules on public.channel_post_comments;
create trigger enforce_channel_comment_rules before insert on public.channel_post_comments
 for each row execute function private.enforce_channel_comment_rules();

-- Publisher assignment. Only owner adds/removes admins; owner/admin can assign publishers.
create or replace function private.set_channel_member_role_impl(p_conversation_id uuid,p_user_id uuid,p_role text)
returns boolean language plpgsql security definer set search_path='pg_catalog','public','private'
as $$
declare v_actor uuid:=auth.uid(); v_creator uuid; v_type text; v_actor_role text;
begin
 if v_actor is null then raise exception using errcode='42501',message='not_authenticated'; end if;
 if p_role not in ('admin','publisher','moderator','subscriber') then
   raise exception using errcode='22023',message='invalid_channel_role';
 end if;
 select type,created_by into v_type,v_creator from public.conversations where id=p_conversation_id for update;
 if not found or v_type<>'channel' then raise exception using errcode='22023',message='not_channel'; end if;
 v_actor_role:=public.conversation_actor_role(p_conversation_id,v_actor);
 if p_role='admin' then
   if v_actor<>v_creator then raise exception using errcode='42501',message='only_owner_can_manage_channel_admins'; end if;
 elsif v_actor<>v_creator and v_actor_role<>'admin' then
   raise exception using errcode='42501',message='channel_role_change_not_permitted';
 end if;
 if p_user_id is null or p_user_id=v_creator then raise exception using errcode='22023',message='cannot_change_channel_owner'; end if;
 update public.conversation_members set role='subscriber' where conversation_id=p_conversation_id and user_id=p_user_id;
 if not found then raise exception using errcode='P0002',message='subscriber_not_found'; end if;
 if p_role in ('admin','publisher','moderator') then
   insert into public.conversation_admins(conversation_id,user_id,role) values(p_conversation_id,p_user_id,p_role)
   on conflict(conversation_id,user_id) do update set role=excluded.role;
 else
   delete from public.conversation_admins where conversation_id=p_conversation_id and user_id=p_user_id;
 end if;
 insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id,details)
 values(p_conversation_id,v_actor,'channel_role_changed',p_user_id,jsonb_build_object('role',p_role));
 return true;
end;
$$;

-- Reject uppercase channel IDs instead of silently lowercasing them.
create or replace function public.set_channel_publication_settings(
 p_conversation_id uuid,p_channel_id text,p_channel_mode text,p_external_mapping_enabled boolean
) returns void language plpgsql security definer set search_path='public','private'
as $$
declare v_owner uuid; v_actor uuid:=auth.uid(); v_id text:=trim(coalesce(p_channel_id,''));
begin
 select created_by into v_owner from public.conversations where id=p_conversation_id and type='channel' for update;
 if not found then raise exception using errcode='22023',message='channel_not_found'; end if;
 if v_actor is null or v_actor<>v_owner then raise exception using errcode='42501',message='channel_owner_only'; end if;
 if v_id !~ '^[a-z0-9._]{6,64}$' then raise exception using errcode='22023',message='invalid_channel_id'; end if;
 if p_channel_mode not in ('one_way','two_way') then raise exception using errcode='22023',message='invalid_channel_mode'; end if;
 update public.conversations set channel_id=v_id,channel_mode=p_channel_mode,
   external_mapping_enabled=coalesce(p_external_mapping_enabled,false),only_admins_can_post=true
 where id=p_conversation_id;
 insert into public.group_audit_logs(conversation_id,actor_id,action,details)
 values(p_conversation_id,v_actor,'channel_publication_settings_changed',
   jsonb_build_object('channel_id',v_id,'channel_mode',p_channel_mode,'external_mapping_enabled',coalesce(p_external_mapping_enabled,false)));
 insert into public.conversation_security_audit(conversation_id,actor_id,action,details)
 values(p_conversation_id,v_actor,'channel_publication_settings_changed',
   jsonb_build_object('channel_id',v_id,'channel_mode',p_channel_mode,'external_mapping_enabled',coalesce(p_external_mapping_enabled,false)));
end;
$$;

create or replace function public.set_chat_permission_setting(p_chat_id uuid,p_permission_code text,p_enabled boolean)
returns void language plpgsql security definer set search_path='public','private'
as $$
declare v_type text; v_role text;
begin
 if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
 select type into v_type from public.conversations where id=p_chat_id for update;
 if v_type not in ('group','channel') then raise exception using errcode='22023',message='chat_not_found'; end if;
 v_role:=public.conversation_actor_role(p_chat_id,auth.uid());
 if v_role not in ('owner','admin') then raise exception using errcode='42501',message='permission_setting_not_permitted'; end if;
 if v_type='group' then
   insert into public.group_settings(chat_id,permission_code,enabled,set_by,updated_at)
   values(p_chat_id,p_permission_code,p_enabled,auth.uid(),now())
   on conflict(chat_id,permission_code) do update set enabled=excluded.enabled,set_by=auth.uid(),updated_at=now();
 else
   insert into public.channel_settings(chat_id,permission_code,enabled,set_by,updated_at)
   values(p_chat_id,p_permission_code,p_enabled,auth.uid(),now())
   on conflict(chat_id,permission_code) do update set enabled=excluded.enabled,set_by=auth.uid(),updated_at=now();
 end if;
end;
$$;
revoke all on function public.set_chat_permission_setting(uuid,text,boolean) from public,anon;
grant execute on function public.set_chat_permission_setting(uuid,text,boolean) to authenticated;

commit;