create or replace function public.get_conversation_permission_matrix(p_conversation_id uuid)
returns table(role text,permission_key text,enabled boolean)
language plpgsql
stable
security definer
set search_path = public, private
as $function$
declare
  v_type text;
  v_settings public.conversation_settings%rowtype;
  v_actor_role text;
  v_role text;
  v_permission text;
  v_value boolean;
begin
  v_actor_role := public.conversation_actor_role(p_conversation_id,auth.uid());
  if v_actor_role is null or v_actor_role not in ('owner','admin') then
    raise exception using errcode='42501',message='permission_denied';
  end if;
  select c.type into v_type from public.conversations c where c.id=p_conversation_id;
  if v_type not in ('group','channel') then raise exception 'conversation_not_found'; end if;
  select cs.* into v_settings from public.conversation_settings cs where cs.conversation_id=p_conversation_id;
  for v_role in
    select unnest(case when v_type='group'
      then array['admin','moderator','member']
      else array['admin','moderator','subscriber'] end)
  loop
    for v_permission in
      select unnest(array[
        'send_messages','send_media','add_members','remove_members','create_invite_link',
        'revoke_invite_link','pin_messages','delete_messages','edit_group_info','mention_all',
        'mute_members','ban_members','approve_join','view_members','react','comment'
      ])
    loop
      select rp.enabled into v_value
      from public.conversation_role_permissions rp
      where rp.conversation_id=p_conversation_id
        and rp.role=v_role
        and rp.permission_key=v_permission;
      if not found then
        v_value:=private.default_role_permission(v_type,v_role,v_permission,v_settings);
      end if;
      if v_type='channel' and v_role<>'admin' and v_permission in (
        'send_messages','send_media','add_members','remove_members','create_invite_link',
        'revoke_invite_link','pin_messages','delete_messages','edit_group_info','mention_all',
        'mute_members','ban_members','approve_join'
      ) then
        v_value:=false;
      end if;
      if v_permission='delete_messages' and v_role<>'admin' then v_value:=false; end if;
      return query select v_role,v_permission,coalesce(v_value,false);
    end loop;
  end loop;
end;
$function$;
