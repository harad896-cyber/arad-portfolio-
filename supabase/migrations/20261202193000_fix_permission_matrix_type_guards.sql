begin;

create or replace function public.set_conversation_role_permission(
  p_conversation_id uuid,p_role text,p_permission text,p_enabled boolean
) returns void
language plpgsql
security definer
set search_path='public','private'
as $$
declare v_type text; v_actor_role text;
begin
  if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  v_actor_role:=public.conversation_actor_role(p_conversation_id,auth.uid());
  if v_actor_role not in ('owner','admin') then raise exception using errcode='42501',message='permission_denied'; end if;
  select type into v_type from public.conversations where id=p_conversation_id;
  if v_type not in ('group','channel') then raise exception 'conversation_not_found'; end if;
  if p_role not in ('admin','moderator','member','subscriber') then raise exception 'invalid_role'; end if;
  if (v_type='group' and p_role='subscriber') or (v_type='channel' and p_role='member') then
    raise exception using errcode='22023',message='role_not_valid_for_conversation_type';
  end if;
  if p_role='admin' and v_actor_role<>'owner' then raise exception using errcode='42501',message='only_owner_can_change_admin_permissions'; end if;
  if v_type='channel' and p_role<>'admin' and p_permission in (
    'send_messages','send_media','add_members','remove_members','create_invite_link',
    'revoke_invite_link','pin_messages','delete_messages','edit_group_info',
    'mention_all','mute_members','ban_members','approve_join'
  ) then raise exception using errcode='42501',message='channel_admin_permission_only'; end if;
  if p_permission='delete_messages' and p_role<>'admin' then raise exception using errcode='42501',message='delete_any_message_admin_only'; end if;
  if p_permission not in (
    'send_messages','send_media','add_members','remove_members','create_invite_link',
    'revoke_invite_link','pin_messages','delete_messages','edit_group_info','mention_all',
    'mute_members','ban_members','approve_join','view_members','react','comment'
  ) then raise exception 'invalid_permission'; end if;

  insert into public.conversation_role_permissions(conversation_id,role,permission_key,enabled,updated_by,updated_at)
  values(p_conversation_id,p_role,p_permission,p_enabled,auth.uid(),now())
  on conflict(conversation_id,role,permission_key) do update
    set enabled=excluded.enabled,updated_by=auth.uid(),updated_at=now();
  insert into public.conversation_security_audit(conversation_id,actor_id,action,details)
  values(p_conversation_id,auth.uid(),'role_permission_changed',
    jsonb_build_object('role',p_role,'permission',p_permission,'enabled',p_enabled,'conversation_type',v_type));
end;
$$;

create or replace function public.get_conversation_permission_matrix(p_conversation_id uuid)
returns table(role text,permission_key text,enabled boolean)
language plpgsql
stable
security definer
set search_path='public','private'
as $$
declare v_type text; v_settings public.conversation_settings%rowtype; v_actor_role text; v_role text; v_permission text; v_value boolean;
begin
  v_actor_role:=public.conversation_actor_role(p_conversation_id,auth.uid());
  if v_actor_role not in ('owner','admin') then raise exception using errcode='42501',message='permission_denied'; end if;
  select type into v_type from public.conversations where id=p_conversation_id;
  if v_type not in ('group','channel') then raise exception 'conversation_not_found'; end if;
  select * into v_settings from public.conversation_settings where conversation_id=p_conversation_id;

  for v_role in select unnest(case when v_type='group'
    then array['admin','moderator','member'] else array['admin','moderator','subscriber'] end)
  loop
    for v_permission in select unnest(array[
      'send_messages','send_media','add_members','remove_members','create_invite_link',
      'revoke_invite_link','pin_messages','delete_messages','edit_group_info','mention_all',
      'mute_members','ban_members','approve_join','view_members','react','comment'
    ])
    loop
      select enabled into v_value from public.conversation_role_permissions
      where conversation_id=p_conversation_id and role=v_role and permission_key=v_permission;
      if not found then v_value:=private.default_role_permission(v_type,v_role,v_permission,v_settings); end if;
      if v_type='channel' and v_role<>'admin' and v_permission in (
        'send_messages','send_media','add_members','remove_members','create_invite_link',
        'revoke_invite_link','pin_messages','delete_messages','edit_group_info',
        'mention_all','mute_members','ban_members','approve_join'
      ) then v_value:=false; end if;
      if v_permission='delete_messages' and v_role<>'admin' then v_value:=false; end if;
      return query select v_role,v_permission,coalesce(v_value,false);
    end loop;
  end loop;
end;
$$;

revoke all on function public.set_conversation_role_permission(uuid,text,text,boolean) from public,anon;
grant execute on function public.set_conversation_role_permission(uuid,text,text,boolean) to authenticated;
revoke all on function public.get_conversation_permission_matrix(uuid) from public,anon;
grant execute on function public.get_conversation_permission_matrix(uuid) to authenticated;

commit;