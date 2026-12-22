-- Keep every matching profile, including users who share the same display name.
-- Search the visible name, legacy full name, and username without deduplicating by label.
create or replace function public.search_profiles(search_text text)
returns table(
  id uuid,
  username text,
  display_name text,
  avatar_url text,
  bio text
)
language sql
stable
set search_path = public
as $function$
  with query as (
    select nullif(btrim(coalesce(search_text, '')), '') as term
  )
  select p.id, p.username, p.display_name, p.avatar_url, p.bio
  from public.profiles p
  cross join query q
  where q.term is not null
    and (
      coalesce(p.display_name, '') ilike '%' || q.term || '%'
      or coalesce(p.full_name, '') ilike '%' || q.term || '%'
      or coalesce(p.username, '') ilike '%' || q.term || '%'
    )
  -- id is the stable tie-breaker; equal names remain separate rows.
  order by
    case when lower(coalesce(p.display_name, '')) = lower(q.term) then 0 else 1 end,
    lower(coalesce(p.display_name, p.full_name, p.username, '')),
    lower(coalesce(p.username, '')),
    p.id
  limit 100;
$function$;

grant execute on function public.search_profiles(text) to authenticated;
