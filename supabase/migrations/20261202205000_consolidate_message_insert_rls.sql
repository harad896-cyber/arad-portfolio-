begin;

drop policy if exists direct_messages_require_friendship on public.messages;
drop policy if exists messages_insert_member on public.messages;

create policy messages_insert_member
on public.messages
for insert
to authenticated
with check (
  sender_id=(select auth.uid())
  and exists (
    select 1 from public.conversation_members cm
    where cm.conversation_id=messages.conversation_id
      and cm.user_id=(select auth.uid())
  )
  and exists (
    select 1
    from public.conversations c
    where c.id=messages.conversation_id
      and (
        (
          c.type='direct'
          and (
            private.conversation_has_prior_messages(c.id)
            or exists (
              select 1
              from public.conversation_members peer
              join public.friend_requests fr
                on fr.status='accepted'
               and (
                 (fr.requester_id=(select auth.uid()) and fr.recipient_id=peer.user_id)
                 or (fr.requester_id=peer.user_id and fr.recipient_id=(select auth.uid()))
               )
              where peer.conversation_id=c.id
                and peer.user_id<>(select auth.uid())
            )
          )
        )
        or (
          c.type in ('group','channel')
          and private.has_conversation_permission(
            c.id,
            case
              when lower(coalesce(messages.message_type,'text')) in ('text','system')
                then 'SEND_MESSAGE'::public.conversation_permission_v2
              else 'SEND_MEDIA'::public.conversation_permission_v2
            end,
            (select auth.uid())
          )
        )
      )
  )
);

commit;