create or replace function public.set_conversation_role_permission(
 p_conversation_id uuid,p_role text,p_permission text,p_enabled boolean
) returns void
language plpgsql security definer set search_path='public','private'
as $$
declare v_type text; v_actor_role text; v_allowed boolean;
begin
 if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
 select type into v_type from public.conversations where id=p_conversation_id for update;
 if v_type not in ('group','channel') then raise exception using errcode='22023',message='conversation_not_found'; end if;
 v_actor_role:=public.conversation_actor_role(p_conversation_id,auth.uid());
 if v_actor_role not in ('owner','admin') then raise exception using errcode='42501',message='permission_denied'; end if;
 if v_type='group' then
   if p_role not in ('admin','member','moderator') then raise exception using errcode='22023',message='role_not_valid_for_group'; end if;
   v_allowed:=p_permission=any(array[
    'send_messages','send_media','send_stickers','add_members','create_invite_link','revoke_invite_link',
    'pin_messages','delete_others_messages','edit_group_info','mention_all','mute_member','remove_member',
    'change_role','approve_join','lock_group','delete_group','leave_group'
   ]);
 else
   if p_role not in ('admin','publisher','subscriber','moderator') then raise exception using errcode='22023',message='role_not_valid_for_channel'; end if;
   v_allowed:=p_permission=any(array[
    'send_messages','send_media','edit_own_message','delete_others_messages','add_admin','remove_admin',
    'edit_channel_info','create_invite_link','revoke_invite_link','pin_messages','mute_channel','react',
    'comment','toggle_comments','cross_post','delete_channel','leave_channel'
   ]);
 end if;
 if not coalesce(v_allowed,false) then raise exception using errcode='22023',message='invalid_permission_for_chat_type'; end if;
 if p_role='admin' and v_actor_role<>'owner' then raise exception using errcode='42501',message='only_owner_can_change_admin_permissions'; end if;
 if v_type='channel' and p_role='publisher' and p_permission in
   ('add_admin','remove_admin','cross_post','delete_channel','toggle_comments','create_invite_link','revoke_invite_link')
 then raise exception using errcode='42501',message='publisher_cannot_manage_channel'; end if;
 if v_type='channel' and p_role='subscriber' and p_permission in
   ('send_messages','send_media','edit_own_message','add_admin','remove_admin','edit_channel_info',
    'create_invite_link','revoke_invite_link','pin_messages','cross_post','delete_channel','toggle_comments')
 then raise exception using errcode='42501',message='subscriber_is_read_only'; end if;
 insert into public.conversation_role_permissions(conversation_id,role,permission_key,enabled,updated_by,updated_at)
 values(p_conversation_id,p_role,p_permission,p_enabled,auth.uid(),now())
 on conflict(conversation_id,role,permission_key) do update
 set enabled=excluded.enabled,updated_by=auth.uid(),updated_at=now();
 insert into public.conversation_security_audit(conversation_id,actor_id,action,details)
 values(p_conversation_id,auth.uid(),'role_permission_changed',
  jsonb_build_object('role',p_role,'permission',p_permission,'enabled',p_enabled,'conversation_type',v_type));
end;
$$;