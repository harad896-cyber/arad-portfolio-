begin;

-- Avoid the reserved PL/pgSQL OLD trigger-record name being shadowed by a
-- query alias. This preserves the original two-second duplicate suppression.
create or replace function private.deduplicate_group_audit_log()
returns trigger
language plpgsql
security definer
set search_path=''
as $$
begin
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtext(coalesce(new.conversation_id::text,'')),
    pg_catalog.hashtext(coalesce(new.actor_id::text,'')||':'||new.action||':'||
      coalesce(new.target_user_id::text,'')||':'||coalesce(new.details::text,''))
  );
  if exists(
    select 1 from public.group_audit_logs existing_log
    where existing_log.conversation_id=new.conversation_id
      and existing_log.actor_id is not distinct from new.actor_id
      and existing_log.action=new.action
      and existing_log.target_user_id is not distinct from new.target_user_id
      and existing_log.details is not distinct from new.details
      and existing_log.created_at>now()-interval '2 seconds'
  ) then
    return null;
  end if;
  return new;
end;
$$;

commit;
