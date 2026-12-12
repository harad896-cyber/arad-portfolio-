begin;

-- Replace duplicate permissive policies with equivalent single policies.
drop policy if exists channel_comments_insert_member on public.channel_post_comments;
drop policy if exists channel_comments_member_insert on public.channel_post_comments;
create policy channel_comments_insert_member
on public.channel_post_comments for insert to authenticated
with check (
  user_id=(select auth.uid())
  and exists (
    select 1 from public.conversations c
    where c.id=channel_post_comments.conversation_id and c.type='channel'
  )
  and exists (
    select 1 from public.conversation_members m
    where m.conversation_id=channel_post_comments.conversation_id
      and m.user_id=(select auth.uid())
  )
  and exists (
    select 1 from public.messages p
    where p.id=channel_post_comments.post_id
      and p.conversation_id=channel_post_comments.conversation_id
      and p.deleted_at is null
  )
  and private.has_conversation_permission(
    conversation_id,'COMMENT'::public.conversation_permission_v2,(select auth.uid())
  )
);

drop policy if exists channel_comments_member_read on public.channel_post_comments;
drop policy if exists channel_comments_select_member on public.channel_post_comments;
create policy channel_comments_select_member
on public.channel_post_comments for select to authenticated
using (
  exists (
    select 1 from public.conversation_members m
    where m.conversation_id=channel_post_comments.conversation_id
      and m.user_id=(select auth.uid())
  )
);

drop policy if exists "admins read group audit" on public.group_audit_logs;
drop policy if exists "group members read group audit" on public.group_audit_logs;
drop policy if exists group_audit_logs_read_member_or_admin on public.group_audit_logs;
create policy group_audit_logs_read_member_or_admin
on public.group_audit_logs for select to authenticated
using (
  private.is_conversation_member(conversation_id,(select auth.uid()))
  or public.is_conversation_admin(conversation_id)
);

drop policy if exists "admins manage group invites" on public.group_invites;
drop policy if exists "members read group invites" on public.group_invites;
drop policy if exists group_invites_select_member_or_admin on public.group_invites;
create policy group_invites_select_member_or_admin
on public.group_invites for select to authenticated
using (
  public.is_conversation_admin(conversation_id)
  or exists (
    select 1 from public.conversation_members cm
    where cm.conversation_id=group_invites.conversation_id
      and cm.user_id=(select auth.uid())
  )
);
drop policy if exists group_invites_insert_admin on public.group_invites;
create policy group_invites_insert_admin
on public.group_invites for insert to authenticated
with check (public.is_conversation_admin(conversation_id));
drop policy if exists group_invites_update_admin on public.group_invites;
create policy group_invites_update_admin
on public.group_invites for update to authenticated
using (public.is_conversation_admin(conversation_id))
with check (public.is_conversation_admin(conversation_id));
drop policy if exists group_invites_delete_admin on public.group_invites;
create policy group_invites_delete_admin
on public.group_invites for delete to authenticated
using (public.is_conversation_admin(conversation_id));

drop policy if exists "admins manage group restrictions" on public.group_member_restrictions;
drop policy if exists "members read group restrictions" on public.group_member_restrictions;
drop policy if exists group_member_restrictions_select_owner_or_admin_or_target on public.group_member_restrictions;
drop policy if exists group_member_restrictions_insert_admin on public.group_member_restrictions;
drop policy if exists group_member_restrictions_update_admin on public.group_member_restrictions;
drop policy if exists group_member_restrictions_delete_admin on public.group_member_restrictions;
create policy group_member_restrictions_select_owner_or_admin_or_target
on public.group_member_restrictions for select to authenticated
using (
  user_id=(select auth.uid())
  or public.is_conversation_admin(conversation_id)
);
create policy group_member_restrictions_insert_admin
on public.group_member_restrictions for insert to authenticated
with check (public.is_conversation_admin(conversation_id));
create policy group_member_restrictions_update_admin
on public.group_member_restrictions for update to authenticated
using (public.is_conversation_admin(conversation_id))
with check (public.is_conversation_admin(conversation_id));
create policy group_member_restrictions_delete_admin
on public.group_member_restrictions for delete to authenticated
using (public.is_conversation_admin(conversation_id));

-- Remove the remaining mutable search_path warning from the immutable default matrix helper.
create or replace function private.default_role_permission(
  p_type text,p_role text,p_permission text,p_settings public.conversation_settings
) returns boolean
language plpgsql
immutable
set search_path=''
as $$
begin
 if p_role='owner' then return true; end if;
 if p_type='channel' then
  if p_permission in ('send_messages','send_media','add_members','remove_members','create_invite_link','revoke_invite_link','pin_messages','delete_messages','edit_group_info','mute_members','ban_members','approve_join') then return p_role='admin'; end if;
  if p_permission='view_members' then return p_role in ('admin','moderator','subscriber'); end if;
  if p_permission='react' then return p_settings.allow_reactions and (p_settings.who_can_react='all_members' or p_role='admin'); end if;
  if p_permission='comment' then return p_settings.comments_enabled and (p_settings.who_can_comment='all_members' or p_role='admin'); end if;
  return false;
 end if;
 if p_type='group' then
  if p_permission in ('send_messages','send_media') then return p_settings.who_can_send_messages='all_members' or p_role in ('admin','owner'); end if;
  if p_permission='add_members' then return p_settings.who_can_add_members='all_members' or p_role in ('admin','owner'); end if;
  if p_permission='create_invite_link' then return p_settings.who_can_create_invite_link='all_members' or p_role in ('admin','owner'); end if;
  if p_permission='pin_messages' then return p_settings.who_can_pin='all_members' or p_role in ('admin','owner'); end if;
  if p_permission='edit_group_info' then return p_settings.who_can_edit_info='all_members' or p_role in ('admin','owner'); end if;
  if p_permission='view_members' then return true; end if;
  if p_permission='react' then return p_settings.allow_reactions; end if;
  if p_permission='delete_messages' then return p_role in ('admin','owner'); end if;
  if p_permission in ('remove_members','ban_members','mute_members','revoke_invite_link','approve_join') then return p_role in ('admin','owner'); end if;
  if p_permission='mention_all' then return p_role in ('admin','owner','moderator'); end if;
 end if;
 return false;
end;
$$;

create index if not exists conversation_security_audit_invite_link_idx
  on public.conversation_security_audit(invite_link_id);
create index if not exists conversation_security_audit_target_user_idx
  on public.conversation_security_audit(target_user_id);
create index if not exists conversation_settings_updated_by_idx
  on public.conversation_settings(updated_by);
create index if not exists group_invites_revoked_by_idx
  on public.group_invites(revoked_by);

commit;