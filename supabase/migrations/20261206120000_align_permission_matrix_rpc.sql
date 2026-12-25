create or replace function public.get_conversation_permission_matrix(p_conversation_id uuid)
returns table(role text,permission_key text,enabled boolean)
language plpgsql stable security definer set search_path='public','private'
as $$
declare v_type text; v_settings public.conversation_settings%rowtype; v_actor_role text;
 v_role text; v_permission text; v_value boolean; v_keys text[];
begin
 v_actor_role:=public.conversation_actor_role(p_conversation_id,auth.uid());
 if v_actor_role is null or v_actor_role not in ('owner','admin') then
   raise exception using errcode='42501',message='permission_denied';
 end if;
 select type into v_type from public.conversations where id=p_conversation_id;
 if v_type not in ('group','channel') then raise exception 'conversation_not_found'; end if;
 select * into v_settings from public.conversation_settings where conversation_id=p_conversation_id;
 if v_type='group' then
   v_keys:=array['send_messages','send_media','send_stickers','add_members','create_invite_link',
     'revoke_invite_link','pin_messages','delete_others_messages','edit_group_info','mention_all',
     'mute_member','remove_member','change_role','approve_join','lock_group','delete_group','leave_group','react'];
 else
   v_keys:=array['send_messages','send_media','edit_own_message','delete_others_messages','add_admin',
     'remove_admin','edit_channel_info','create_invite_link','revoke_invite_link','pin_messages',
     'mute_channel','react','comment','toggle_comments','cross_post','delete_channel','leave_channel'];
 end if;
 for v_role in select unnest(case when v_type='group' then array['admin','member'] else array['admin','publisher','subscriber'] end)
 loop
   foreach v_permission in array v_keys loop
     select rp.enabled into v_value from public.conversation_role_permissions rp
       where rp.conversation_id=p_conversation_id and rp.role=v_role and rp.permission_key=v_permission;
     if not found then
       if v_permission in ('add_admin','remove_admin','cross_post','delete_channel') then v_value:=false;
       elsif v_permission='delete_group' then v_value:=false;
       elsif v_permission='change_role' then v_value:=v_type='group' and v_role='admin';
       elsif v_permission='lock_group' then v_value:=v_type='group' and v_role='admin';
       elsif v_permission='toggle_comments' then v_value:=v_type='channel' and v_role='admin';
       elsif v_permission='mute_channel' or v_permission in ('leave_group','leave_channel') then v_value:=true;
       elsif v_permission='delete_others_messages' then v_value:=v_role='admin';
       elsif v_permission='edit_own_message' then v_value:=v_type='channel' and v_role in ('admin','publisher');
       else v_value:=private.default_role_permission(v_type,v_role,
          case v_permission when 'send_stickers' then 'send_stickers_gifs'
            when 'mute_member' then 'mute_members' when 'remove_member' then 'remove_members'
            when 'delete_others_messages' then 'delete_messages' else v_permission end,
          v_settings);
       end if;
     end if;
     if v_type='channel' and v_role='subscriber' and v_permission in
       ('send_messages','send_media','edit_own_message','add_admin','remove_admin','edit_channel_info',
        'create_invite_link','revoke_invite_link','pin_messages','toggle_comments','cross_post','delete_channel')
       then v_value:=false; end if;
     if v_type='channel' and v_role='publisher' and v_permission in
       ('add_admin','remove_admin','edit_channel_info','create_invite_link','revoke_invite_link',
        'pin_messages','toggle_comments','cross_post','delete_channel','delete_others_messages')
       then v_value:=false; end if;
     if v_type='channel' and v_role='admin' and v_permission in
       ('add_admin','remove_admin','cross_post','delete_channel') then v_value:=false; end if;
     if v_type='group' and v_role='member' and v_permission in
       ('create_invite_link','revoke_invite_link','pin_messages','delete_others_messages',
        'edit_group_info','mention_all','mute_member','remove_member','change_role','approve_join',
        'lock_group','delete_group') then v_value:=false; end if;
     if v_type='group' and v_role='admin' and v_permission='delete_group' then v_value:=false; end if;
     if v_type='group' and v_role='member' and v_permission='remove_member' then v_value:=false; end if;
     if v_type='group' then
       select enabled into v_value from public.group_settings
         where chat_id=p_conversation_id and permission_code=v_permission;
       if found and not v_value then return query select v_role,v_permission,false; continue; end if;
     else
       select enabled into v_value from public.channel_settings
         where chat_id=p_conversation_id and permission_code=v_permission;
       if found and not v_value then return query select v_role,v_permission,false; continue; end if;
     end if;
     return query select v_role,v_permission,coalesce(v_value,false);
   end loop;
 end loop;
end;
$$;