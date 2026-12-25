-- Return aggregate membership statistics without exposing hidden member identities.
create or replace function public.get_group_member_stats(p_conversation_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $function$
declare
  v_owner uuid;
  v_type text;
  v_total bigint;
  v_online bigint;
begin
  if auth.uid() is null then
    raise exception using errcode = '42501', message = 'not_authenticated';
  end if;

  select c.created_by, c.type
    into v_owner, v_type
    from public.conversations c
   where c.id = p_conversation_id;

  if not found or v_type <> 'group' then
    raise exception using errcode = '22023', message = 'not_group';
  end if;

  if v_owner is distinct from auth.uid()
     and not private.is_conversation_member(p_conversation_id, auth.uid()) then
    raise exception using errcode = '42501', message = 'group_membership_required';
  end if;

  with group_people as (
    select cm.user_id
      from public.conversation_members cm
     where cm.conversation_id = p_conversation_id
    union
    select v_owner
  )
  select count(*)::bigint,
         count(*) filter (where coalesce(p.is_online, false))::bigint
    into v_total, v_online
    from group_people gp
    left join public.profiles p on p.id = gp.user_id;

  return jsonb_build_object(
    'member_count', coalesce(v_total, 0),
    'online_count', coalesce(v_online, 0)
  );
end;
$function$;

revoke all on function public.get_group_member_stats(uuid) from public, anon;
grant execute on function public.get_group_member_stats(uuid) to authenticated, service_role;
