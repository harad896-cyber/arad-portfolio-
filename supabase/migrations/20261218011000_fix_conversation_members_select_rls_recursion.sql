-- Break the self-referential RLS path in conversation_members SELECT.
-- The old policy queried conversation_members again as "actor", which re-entered
-- the same SELECT policy and caused PostgreSQL 42P17.
create or replace function private.has_member_view_override(
  p_conversation_id uuid,
  p_user_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
set row_security = 'off'
as $function$
  select exists (
    select 1
    from public.conversation_members actor
    join public.conversation_permission_overrides o
      on o.conversation_id = actor.conversation_id
     and o.user_id = actor.user_id
    where actor.conversation_id = p_conversation_id
      and actor.user_id = p_user_id
      and actor.role = 'moderator'
      and o.permission = 'VIEW_MEMBERS'::public.conversation_permission_v2
      and o.allowed is true
  );
$function$;

revoke all on function private.has_member_view_override(uuid, uuid) from public, anon;
grant usage on schema private to authenticated;
grant execute on function private.has_member_view_override(uuid, uuid) to authenticated;

drop policy if exists members_select_member on public.conversation_members;
create policy members_select_member
on public.conversation_members
for select
to authenticated
using (
  user_id = (select auth.uid())
  or (
    private.is_conversation_member(conversation_id, (select auth.uid()))
    and not exists (
      select 1
      from public.conversations c
      where c.id = conversation_members.conversation_id
        and c.type = 'group'
        and c.group_hide_members = true
    )
  )
  or private.is_group_admin(conversation_id, (select auth.uid()))
  or private.has_member_view_override(conversation_id, (select auth.uid()))
);
