begin;

-- This function is invoked only by the messages INSERT trigger. Clients must
-- not be able to call it as an RPC endpoint.
revoke all on function public.enforce_direct_message_new_recipient_limit()
  from public, anon, authenticated;

-- The primary key already creates a unique btree index on conversation_id.
-- Remove the second identical index to avoid duplicate write and storage cost.
drop index if exists public.group_custom_settings_conversation_id_uidx;

commit;
