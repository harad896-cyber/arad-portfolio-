create or replace function public.is_conversation_manager(p_chat_id uuid,p_user_id uuid default auth.uid())
returns boolean language sql stable security definer set search_path=''
as $$
 select public.conversation_actor_role(p_chat_id,p_user_id) in ('owner','admin');
$$;
revoke all on function public.is_conversation_manager(uuid,uuid) from public,anon;
grant execute on function public.is_conversation_manager(uuid,uuid) to authenticated;

drop policy if exists group_settings_read_members on public.group_settings;
create policy group_settings_read_members on public.group_settings
 for select to authenticated
 using (public.has_conversation_permission(chat_id,'view_members',(select auth.uid())));
drop policy if exists channel_settings_read_members on public.channel_settings;
create policy channel_settings_read_members on public.channel_settings
 for select to authenticated
 using (public.has_conversation_permission(chat_id,'view_members',(select auth.uid())));
drop policy if exists conversation_action_audit_read_staff on public.conversation_action_audit;
create policy conversation_action_audit_read_staff on public.conversation_action_audit
 for select to authenticated
 using (public.is_conversation_manager(conversation_id,(select auth.uid())));