begin;

create or replace function public.search_conversation_addable_users(p_conversation_id uuid,p_query text)
returns table(id uuid,username text,display_name text,avatar_url text)
language plpgsql
stable
security definer
set search_path=''
as $$
declare
  v_q text:=regexp_replace(btrim(coalesce(p_query,'')),'^@','');
  v_phone text;
begin
  if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  if char_length(v_q)<2 or char_length(v_q)>80 then raise exception 'search_query_invalid'; end if;
  if not private.has_conversation_permission(
    p_conversation_id,'ADD_MEMBER'::public.conversation_permission_v2,auth.uid()
  ) then raise exception using errcode='42501',message='add_member_not_permitted'; end if;
  v_phone:=regexp_replace(v_q,'[^0-9+]','','g');

  return query
    select p.id,p.username,p.display_name,p.avatar_url
    from public.profiles p
    where p.id<>auth.uid()
      and (
        lower(coalesce(p.username,'')) like lower(v_q)||'%'
        or lower(coalesce(p.display_name,'')) like lower(v_q)||'%'
        or (v_phone<>'' and regexp_replace(coalesce(p.phone,''),'[^0-9+]','','g')=v_phone)
      )
      and not exists(
        select 1 from public.conversation_members cm
        where cm.conversation_id=p_conversation_id and cm.user_id=p.id
      )
      and not exists(
        select 1 from public.group_banned_members b
        where b.conversation_id=p_conversation_id and b.user_id=p.id
      )
    order by case when lower(coalesce(p.username,''))=lower(v_q) then 0 else 1 end,
      p.display_name nulls last
    limit 20;
end;
$$;

create index if not exists profiles_username_lower_prefix_idx
  on public.profiles (lower(username) text_pattern_ops) where username is not null;
create index if not exists profiles_display_name_lower_prefix_idx
  on public.profiles (lower(display_name) text_pattern_ops) where display_name is not null;
create index if not exists profiles_phone_normalized_idx
  on public.profiles ((regexp_replace(coalesce(phone,''),'[^0-9+]','','g')));

commit;