begin;

create or replace function public.update_channel_protection_setting(
  p_conversation_id uuid,
  p_enabled boolean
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
  select group_protect_content into v_old
  from public.conversations
  where id=p_conversation_id and type='channel'
  for update;
  if not found then raise exception 'not_channel'; end if;
  update public.conversations
  set group_protect_content=coalesce(p_enabled,false)
  where id=p_conversation_id
    and group_protect_content is distinct from coalesce(p_enabled,false);
  if found then
    insert into public.group_audit_logs(conversation_id,actor_id,action,details)
    values(p_conversation_id,auth.uid(),'channel_content_protection_updated',
      jsonb_build_object('enabled',coalesce(p_enabled,false)));
  end if;
end;
$$;

revoke all on function public.update_channel_protection_setting(uuid,boolean) from public,anon;
grant execute on function public.update_channel_protection_setting(uuid,boolean) to authenticated;

commit;
