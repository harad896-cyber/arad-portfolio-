-- Supabase Storage protects storage.objects from direct SQL deletes.
-- Keep expiry cleanup database-only until a Storage API worker is deployed.

CREATE OR REPLACE FUNCTION private.delete_expired_messages()
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO 'public', 'private'
AS $function$
declare
  n integer;
begin
  delete from public.messages
  where expires_at is not null
    and expires_at <= now();
  get diagnostics n = row_count;
  return n;
end;
$function$
