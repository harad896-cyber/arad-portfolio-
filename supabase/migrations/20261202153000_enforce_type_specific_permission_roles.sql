-- Enforce group-only member and channel-only subscriber roles at the database boundary.
create or replace function public.set_conversation_role_permission(
  p_conversation_id uuid,p_role text,p_permission text,p_enabled boolean
) returns void
language plpgsql security definer set search_path='public','private'
as $$
declare v_type text;
begin
  if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  if public.conversation_actor_role(p_conversation_id,auth.uid()) not in ('owner','admin') then
    raise exception using errcode='42501',message='permission_denied';
  end if;
  select type into v_type from public.conversations where id=p_conversation_id;
  if v_type not in ('group','channel') then raise exception 'conversation_not_found'; end if;
  if p_role not in ('admin','moderator','member','subscriber') then raise exception 'invalid_role'; end if;
  if (v_type='group' and p_role='subscriber') or (v_type='channel' and p_role='member') then
    raise exception using errcode='22023',message='role_not_valid_for_conversation_type';
  end if;
  if p_role='admin' and public.conversation_actor_role(p_conversation_id,auth.uid())<>'owner' then
    raise exception using errcode='42501',message='only_owner_can_change_admin_permissions';
  end if;
  if v_type='channel' and p_role<>'admin' and p_permission in
    ('send_messages','send_media','add_members','create_invite_link','revoke_invite_link',
     'pin_messages','delete_messages','edit_group_info','mute_members','ban_members','approve_join') then
    raise exception using errcode='42501',message='channel_admin_permission_only';
  end if;
  if p_permission='delete_messages' and p_role not in ('admin') then
    raise exception using errcode='42501',message='delete_any_message_admin_only';
  end if;
  if p_permission not in
    ('send_messages','send_media','add_members','remove_members','create_invite_link',
     'revoke_invite_link','pin_messages','delete_messages','edit_group_info','mention_all',
     'mute_members','ban_members','approve_join','view_members','react','comment') then
    raise exception 'invalid_permission';
  end if;
  insert into public.conversation_role_permissions(conversation_id,role,permission_key,enabled,updated_by,updated_at)
  values(p_conversation_id,p_role,p_permission,p_enabled,auth.uid(),now())
  on conflict(conversation_id,role,permission_key) do update
    set enabled=excluded.enabled,updated_by=auth.uid(),updated_at=now();
  insert into public.conversation_security_audit(conversation_id,actor_id,action,details)
  values(p_conversation_id,auth.uid(),'role_permission_changed',
    jsonb_build_object('role',p_role,'permission',p_permission,'enabled',p_enabled,'conversation_type',v_type));
end $$;
