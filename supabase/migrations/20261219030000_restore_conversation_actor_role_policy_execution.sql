-- RLS policies for per-conversation group/channel settings call this helper.
-- Authenticated clients need EXECUTE for policy evaluation; the helper only
-- resolves a role for the supplied conversation/user pair and does not mutate data.
grant execute on function public.conversation_actor_role(uuid, uuid) to authenticated;
