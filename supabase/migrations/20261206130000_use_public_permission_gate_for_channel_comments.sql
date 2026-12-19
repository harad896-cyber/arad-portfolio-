-- RLS policies must call the public permission gate, not the private helper
-- (the private helper is intentionally not executable by client roles).
drop policy if exists channel_comments_insert_member on public.channel_post_comments;
create policy channel_comments_insert_member on public.channel_post_comments
for insert to authenticated
with check (
 user_id=(select auth.uid())
 and exists(select 1 from public.conversations c where c.id=channel_post_comments.conversation_id and c.type='channel' and c.channel_mode='two_way')
 and exists(select 1 from public.conversation_members m where m.conversation_id=channel_post_comments.conversation_id and m.user_id=(select auth.uid()))
 and exists(select 1 from public.messages p where p.id=channel_post_comments.post_id and p.conversation_id=channel_post_comments.conversation_id and p.deleted_at is null)
 and public.has_conversation_permission(conversation_id,'comment',(select auth.uid()))
);
drop policy if exists channel_comments_update_own on public.channel_post_comments;
create policy channel_comments_update_own on public.channel_post_comments
for update to authenticated
using (
 user_id=(select auth.uid()) and deleted_at is null
 and exists(select 1 from public.conversation_members m where m.conversation_id=channel_post_comments.conversation_id and m.user_id=(select auth.uid()))
 and public.has_conversation_permission(conversation_id,'comment',(select auth.uid()))
)
with check (
 user_id=(select auth.uid())
 and exists(select 1 from public.conversation_members m where m.conversation_id=channel_post_comments.conversation_id and m.user_id=(select auth.uid()))
 and public.has_conversation_permission(conversation_id,'comment',(select auth.uid()))
 and exists(select 1 from public.messages p where p.id=channel_post_comments.post_id and p.conversation_id=channel_post_comments.conversation_id)
);
drop policy if exists channel_comments_delete_own_or_admin on public.channel_post_comments;
create policy channel_comments_delete_own_or_admin on public.channel_post_comments
for delete to authenticated
using (
 user_id=(select auth.uid())
 or public.has_conversation_permission(conversation_id,'delete_others_messages',(select auth.uid()))
);