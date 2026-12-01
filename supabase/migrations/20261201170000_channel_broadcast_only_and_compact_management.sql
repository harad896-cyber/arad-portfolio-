-- Channels are broadcast-only. Do not rely on a client-editable setting
-- to decide whether subscribers can publish.
create or replace function public.enforce_channel_admin_posting()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_type text;
  v_owner uuid;
  v_actor uuid := auth.uid();
  v_is_admin boolean := false;
begin
  select c.type, c.created_by
    into v_type, v_owner
    from public.conversations c
   where c.id = new.conversation_id;

  if v_type = 'channel' then
    if v_actor is not null then
      v_is_admin := v_actor = v_owner
        or exists (
          select 1
            from public.conversation_admins ca
           where ca.conversation_id = new.conversation_id
             and ca.user_id = v_actor
             and ca.role in ('owner', 'admin')
        )
        or exists (
          select 1
            from public.conversation_members cm
           where cm.conversation_id = new.conversation_id
             and cm.user_id = v_actor
             and cm.role in ('owner', 'admin')
        );
    end if;

    if not coalesce(v_is_admin, false) then
      raise exception 'channel_admins_only' using errcode = '42501';
    end if;
  elsif v_type = 'group' then
    if exists (
      select 1
        from public.conversations c
       where c.id = new.conversation_id
         and c.only_admins_can_post = true
    ) and not public.is_group_admin(new.conversation_id) then
      raise exception 'group_admins_only' using errcode = '42501';
    end if;
  end if;

  return new;
end;
$$;

drop trigger if exists messages_channel_admin_only on public.messages;
create trigger messages_channel_admin_only
before insert on public.messages
for each row
execute function public.enforce_channel_admin_posting();

revoke all on function public.enforce_channel_admin_posting() from public, anon;
grant execute on function public.enforce_channel_admin_posting() to authenticated;

-- Keep the flag consistent for UI/read clients, but enforcement above does not
-- depend on this value for channels.
update public.conversations
   set only_admins_can_post = true
 where type = 'channel'
   and only_admins_can_post is distinct from true;
