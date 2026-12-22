-- Permit a sender to remove only their own failed media upload rows.
-- The attachment row is deleted first by the client; the message policy then
-- allows deletion only when no attachment metadata remains.
drop policy if exists message_attachments_delete_own_message
  on public.message_attachments;
create policy message_attachments_delete_own_message
on public.message_attachments
for delete
to authenticated
using (
  exists (
    select 1
    from public.messages m
    where m.id = message_attachments.message_id
      and m.sender_id = (select auth.uid())
      and m.deleted_at is null
  )
);

drop policy if exists messages_delete_own_unattached_media
  on public.messages;
create policy messages_delete_own_unattached_media
on public.messages
for delete
to authenticated
using (
  sender_id = (select auth.uid())
  and deleted_at is null
  and message_type in ('image','video','audio','voice','file','document')
  and not exists (
    select 1
    from public.message_attachments a
    where a.message_id = messages.id
  )
);
