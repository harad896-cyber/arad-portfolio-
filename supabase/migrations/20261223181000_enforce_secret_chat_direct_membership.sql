-- Secret Chat is a direct-message feature. Enforce this in RLS as well
-- as in the Flutter entry point so clients cannot write ciphertext into groups.
begin;

drop policy if exists secret_messages_select_member on public.secret_messages;
create policy secret_messages_select_member
on public.secret_messages
for select to authenticated
using (
  exists (
    select 1
    from public.conversations c
    where c.id = secret_messages.conversation_id
      and c.type = 'direct'
      and (select count(*) from public.conversation_members cm
           where cm.conversation_id = c.id) = 2
      and exists (
        select 1 from public.conversation_members mine
        where mine.conversation_id = c.id
          and mine.user_id = (select auth.uid())
      )
  )
);

drop policy if exists secret_messages_insert_member on public.secret_messages;
create policy secret_messages_insert_member
on public.secret_messages
for insert to authenticated
with check (
  sender_id = (select auth.uid())
  and exists (
    select 1
    from public.conversations c
    where c.id = secret_messages.conversation_id
      and c.type = 'direct'
      and (select count(*) from public.conversation_members cm
           where cm.conversation_id = c.id) = 2
      and exists (
        select 1 from public.conversation_members mine
        where mine.conversation_id = c.id
          and mine.user_id = (select auth.uid())
      )
  )
);

commit;
