drop policy if exists messages_sender_update on public.messages;
create policy messages_sender_update on public.messages
for update to authenticated
using (
 sender_id=(select auth.uid())
 and deleted_at is null
 and exists(select 1 from public.conversation_members cm
   where cm.conversation_id=messages.conversation_id and cm.user_id=(select auth.uid()))
 and (
   not exists(select 1 from public.conversations c where c.id=messages.conversation_id and c.type='channel')
   or public.has_conversation_permission(conversation_id,'edit_own_message',(select auth.uid()))
 )
)
with check (
 sender_id=(select auth.uid())
 and exists(select 1 from public.conversation_members cm
   where cm.conversation_id=messages.conversation_id and cm.user_id=(select auth.uid()))
 and (
   not exists(select 1 from public.conversations c where c.id=messages.conversation_id and c.type='channel')
   or public.has_conversation_permission(conversation_id,'edit_own_message',(select auth.uid()))
 )
 and ((deleted_at is null) or (body is null))
);