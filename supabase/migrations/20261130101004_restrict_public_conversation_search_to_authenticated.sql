revoke all on function public.search_public_conversations(text) from public, anon;
grant execute on function public.search_public_conversations(text) to authenticated;