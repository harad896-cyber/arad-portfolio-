-- Securely expose only the other participant's minimal profile to a member
-- loading their own direct-chat list. Group and channel metadata remains in
-- public.conversations and is never inferred from member profiles.
begin;

create or replace function public.get_home_chat_peers(p_conversation_ids uuid[])
returns table (
  conversation_id uuid,
  user_id uuid,
  username text,
  display_name text,
  full_name text,
  avatar_url text,
  is_online boolean
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    c.id,
    peer.user_id,
    p.username,
    p.display_name,
    p.full_name,
    p.avatar_url,
    coalesce(p.is_online, false)
  from public.conversations c
  join public.conversation_members mine
    on mine.conversation_id = c.id
   and mine.user_id = auth.uid()
  join public.conversation_members peer
    on peer.conversation_id = c.id
   and peer.user_id <> auth.uid()
  join public.profiles p
    on p.id = peer.user_id
  where auth.uid() is not null
    and c.type = 'direct'
    and c.id = any(coalesce(p_conversation_ids, array[]::uuid[]))
    and (
      select count(*)
      from public.conversation_members all_members
      where all_members.conversation_id = c.id
    ) = 2;
$$;

revoke all on function public.get_home_chat_peers(uuid[]) from public, anon;
grant execute on function public.get_home_chat_peers(uuid[]) to authenticated;

commit;
