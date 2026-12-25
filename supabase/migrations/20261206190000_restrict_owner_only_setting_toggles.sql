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
 if v_type='group' and p_permission_code='delete_group' and v_role<>'owner' then
  raise exception using errcode='42501',message='only_owner_can_configure_group_deletion';
 end if;
 if v_type='channel' and p_permission_code in ('cross_post','add_admin','remove_admin','delete_channel') and v_role<>'owner' then
  raise exception using errcode='42501',message='only_owner_can_configure_channel_staff_and_cross_post';
 end if;
 if v_type='group' then
  insert into public.group_settings(chat_id,permission_code,enabled,set_by,updated_at)
   values(p_chat_id,p_permission_code,p_enabled,auth.uid(),now())
  on conflict(chat_id,permission_code) do update
   set enabled=excluded.enabled,set_by=auth.uid(),updated_at=now();
 else
  insert into public.channel_settings(chat_id,permission_code,enabled,set_by,updated_at)
   values(p_chat_id,p_permission_code,p_enabled,auth.uid(),now())
  on conflict(chat_id,permission_code) do update
   set enabled=excluded.enabled,set_by=auth.uid(),updated_at=now();
 end if;
end;
$$;