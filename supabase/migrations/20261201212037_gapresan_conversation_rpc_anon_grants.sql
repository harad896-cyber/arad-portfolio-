-- These RPCs are intended for authenticated GapResan users only.
-- Each function still performs its own authorization checks.
revoke execute on function public.add_conversation_member(uuid,uuid) from anon;
revoke execute on function public.search_conversation_addable_users(uuid,text) from anon;
revoke execute on function public.report_conversation(uuid,text,text) from anon;

-- The default resolver reads only its supplied settings row and uses no caller-controlled objects.
alter function private.default_role_permission(text,text,text,public.conversation_settings)
  set search_path = pg_catalog, public;
