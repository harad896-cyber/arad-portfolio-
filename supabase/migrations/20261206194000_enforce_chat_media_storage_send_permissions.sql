
drop policy if exists chat_media_insert_member on storage.objects;
create policy chat_media_insert_member on storage.objects
for insert to authenticated
with check (
  bucket_id='chat-media'
  and owner_id=(select auth.uid())::text
  and split_part(name,'/',1)<>''
  and exists (
    select 1
    from public.conversations c
    join public.conversation_members cm
      on cm.conversation_id=c.id
     and cm.user_id=(select auth.uid())
    where c.id=nullif(split_part(objects.name,'/',1),'')::uuid
      and (
        c.type='direct'
        or (
          c.type in ('group','channel')
          and private.can_send_conversation_message(
            c.id,(select auth.uid()),'image'
          )
        )
      )
  )
);
