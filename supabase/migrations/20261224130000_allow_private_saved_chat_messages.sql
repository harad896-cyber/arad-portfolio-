-- Allow only the creator/member to send messages into their own private
-- Saved Messages conversation. Existing direct/group/channel rules are kept.
drop policy if exists "messages_insert_member" on public.messages;
create policy "messages_insert_member"
on public.messages
for insert
to authenticated
with check (
  sender_id = (select auth.uid())
  and (
    exists (
      select 1 from public.conversation_members cm
      where cm.conversation_id = messages.conversation_id
        and cm.user_id = (select auth.uid())
    )
    or exists (
      select 1 from public.conversations c
      where c.id = messages.conversation_id
        and c.created_by = (select auth.uid())
    )
    or exists (
      select 1 from public.conversation_admins ca
      where ca.conversation_id = messages.conversation_id
        and ca.user_id = (select auth.uid())
    )
  )
  and exists (
    select 1
    from public.conversations c
    where c.id = messages.conversation_id
      and (
        (
          c.type = 'direct'
          and (
            private.conversation_has_prior_messages(c.id)
            or exists (
              select 1
              from public.conversation_members peer
              join public.friend_requests fr
                on fr.status = 'accepted'
               and (
                 (fr.requester_id = (select auth.uid()) and fr.recipient_id = peer.user_id)
                 or (fr.requester_id = peer.user_id and fr.recipient_id = (select auth.uid()))
               )
              where peer.conversation_id = c.id
                and peer.user_id <> (select auth.uid())
            )
          )
        )
        or (
          c.type = 'saved'
          and c.created_by = (select auth.uid())
          and c.is_public = false
          and c.invite_code is null
          and exists (
            select 1 from public.conversation_members self_member
            where self_member.conversation_id = c.id
              and self_member.user_id = (select auth.uid())
          )
        )
        or (
          c.type in ('group', 'channel')
          and private.can_send_conversation_message(
            c.id,
            (select auth.uid()),
            messages.message_type
          )
        )
      )
  )
);
