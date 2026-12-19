-- Keep the group reactions toggle and the permission resolver on the same
-- conversation-scoped source of truth.
begin;

create or replace function private.ensure_group_custom_settings_row()
returns trigger
language plpgsql
security definer
set search_path='public','private'
as $function$
begin
  if new.type='group' then
    insert into public.group_custom_settings(conversation_id)
    values(new.id)
    on conflict (conversation_id) do nothing;

    insert into public.conversation_settings(conversation_id,allow_reactions)
    values(new.id,coalesce(new.allow_reactions,true))
    on conflict (conversation_id) do nothing;
  end if;
  return new;
end;
$function$;

create or replace function private.sync_group_reactions_to_conversation_settings()
returns trigger
language plpgsql
security definer
set search_path='public','private'
as $function$
begin
  if new.type='group' and new.allow_reactions is distinct from old.allow_reactions then
    insert into public.conversation_settings(conversation_id,allow_reactions,updated_by,updated_at)
    values(new.id,new.allow_reactions,auth.uid(),now())
    on conflict (conversation_id) do update
      set allow_reactions=excluded.allow_reactions,
          updated_by=excluded.updated_by,
          updated_at=now();
  end if;
  return new;
end;
$function$;

drop trigger if exists sync_group_reactions_to_conversation_settings on public.conversations;
create trigger sync_group_reactions_to_conversation_settings
after update of allow_reactions on public.conversations
for each row execute function private.sync_group_reactions_to_conversation_settings();

-- Backfill only missing rows. Existing per-group choices remain untouched.
insert into public.conversation_settings(conversation_id,allow_reactions)
select c.id,coalesce(c.allow_reactions,true)
from public.conversations c
where c.type='group'
on conflict (conversation_id) do nothing;

commit;
