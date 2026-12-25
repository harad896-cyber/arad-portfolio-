-- Delete expired message media from Storage before message_attachments cascade.

CREATE OR REPLACE FUNCTION private.delete_expired_messages()
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO 'public', 'private', 'storage'
AS $function$
declare
  n integer := 0;
begin
  -- Delete uploaded media objects before the message rows cascade-delete their
  -- attachment metadata. Keep a file if any non-expiring message still points
  -- at the same bucket/path.
  with expired as materialized (
    select m.id
    from public.messages m
    where m.expires_at is not null
      and m.expires_at <= now()
    order by m.expires_at, m.id
    limit 1000
    for update skip locked
  ),
  expired_files as materialized (
    select distinct a.bucket_id, a.storage_path
    from public.message_attachments a
    join expired e on e.id = a.message_id
    where a.bucket_id is not null
      and nullif(btrim(a.storage_path), '') is not null
  ),
  removed_objects as (
    delete from storage.objects o
    using expired_files f
    where o.bucket_id = f.bucket_id
      and o.name = f.storage_path
      and not exists (
        select 1
        from public.message_attachments keep_a
        join public.messages keep_m on keep_m.id = keep_a.message_id
        where keep_a.bucket_id = o.bucket_id
          and keep_a.storage_path = o.name
          and keep_m.id not in (select id from expired)
      )
    returning o.id
  ),
  removed_messages as (
    delete from public.messages m
    using expired e
    where m.id = e.id
    returning m.id
  )
  select count(*) into n from removed_messages;

  return n;
end;
$function$
