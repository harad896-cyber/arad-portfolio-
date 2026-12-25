-- GapResan: server-side member discovery, member addition and conversation reports.
begin;

create table if not exists public.conversation_reports (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  reporter_id uuid not null references auth.users(id) on delete cascade,
  reason text not null check (reason in ('spam','abuse','violence','scam','other')),
  details text not null default '' check (char_length(details) <= 2000),
  status text not null default 'open' check (status in ('open','reviewing','resolved','dismissed')),
  created_at timestamptz not null default now()
);
create index if not exists conversation_reports_open_idx
  on public.conversation_reports(status,created_at desc);

alter table public.conversation_reports enable row level security;
drop policy if exists conversation_reports_reporter_read on public.conversation_reports;
create policy conversation_reports_reporter_read on public.conversation_reports
  for select to authenticated using (reporter_id=auth.uid());

create or replace function public.search_conversation_addable_users(
  p_conversation_id uuid, p_query text
) returns table(id uuid, username text, display_name text, avatar_url text)
language plpgsql stable security definer set search_path=''
as $$
declare v_q text:=regexp_replace(btrim(coalesce(p_query,'')),'^@','');
begin
  if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  if char_length(v_q)<2 or char_length(v_q)>80 then raise exception 'search_query_invalid'; end if;
  if not private.has_conversation_permission(p_conversation_id,'ADD_MEMBER'::public.conversation_permission_v2,auth.uid()) then
    raise exception using errcode='42501',message='add_member_not_permitted';
  end if;
  return query
    select p.id,p.username,p.display_name,p.avatar_url
    from public.profiles p
    where p.id<>auth.uid()
      and (
        lower(coalesce(p.username,'')) like lower(v_q)||'%'
        or lower(coalesce(p.display_name,'')) like lower(v_q)||'%'
        or (regexp_replace(v_q,'[^0-9+]','','g')=coalesce(p.phone,''))
      )
      and not exists(select 1 from public.conversation_members cm where cm.conversation_id=p_conversation_id and cm.user_id=p.id)
      and not exists(select 1 from public.group_banned_members b where b.conversation_id=p_conversation_id and b.user_id=p.id)
    order by case when lower(coalesce(p.username,''))=lower(v_q) then 0 else 1 end,
      p.display_name nulls last
    limit 20;
end $$;

create or replace function public.add_conversation_member(
  p_conversation_id uuid,p_user_id uuid
) returns jsonb
language plpgsql security definer set search_path=''
as $$
declare v_type text; v_rows integer;
begin
  if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  if p_user_id is null or p_user_id=auth.uid() then raise exception 'invalid_target_user'; end if;
  if not private.has_conversation_permission(p_conversation_id,'ADD_MEMBER'::public.conversation_permission_v2,auth.uid()) then
    raise exception using errcode='42501',message='add_member_not_permitted';
  end if;
  select c.type into v_type from public.conversations c where c.id=p_conversation_id for update;
  if v_type not in ('group','channel') then raise exception 'conversation_not_found'; end if;
  if not exists(select 1 from public.profiles p where p.id=p_user_id) then raise exception 'user_not_found'; end if;
  if exists(select 1 from public.group_banned_members b where b.conversation_id=p_conversation_id and b.user_id=p_user_id) then
    raise exception using errcode='42501',message='target_user_banned';
  end if;
  insert into public.conversation_members(conversation_id,user_id,role)
  values(p_conversation_id,p_user_id,case when v_type='channel' then 'subscriber' else 'member' end)
  on conflict(conversation_id,user_id) do nothing;
  get diagnostics v_rows=row_count;
  if v_rows>0 then
    insert into public.conversation_security_audit(conversation_id,actor_id,action,target_user_id,details)
    values(p_conversation_id,auth.uid(),'member_added',p_user_id,jsonb_build_object('type',v_type));
    insert into public.group_audit_logs(conversation_id,actor_id,action,target_user_id)
    values(p_conversation_id,auth.uid(),'member_added',p_user_id);
  end if;
  return jsonb_build_object('status',case when v_rows>0 then 'added' else 'already_member' end,'type',v_type);
end $$;

create or replace function public.report_conversation(
  p_conversation_id uuid,p_reason text,p_details text default ''
) returns uuid
language plpgsql security definer set search_path=''
as $$
declare v_id uuid;
begin
  if auth.uid() is null then raise exception using errcode='42501',message='not_authenticated'; end if;
  if p_reason not in ('spam','abuse','violence','scam','other') then raise exception 'invalid_report_reason'; end if;
  if char_length(coalesce(p_details,''))>2000 then raise exception 'report_details_too_long'; end if;
  if not exists(select 1 from public.conversation_members cm where cm.conversation_id=p_conversation_id and cm.user_id=auth.uid()) then
    raise exception using errcode='42501',message='not_a_member';
  end if;
  insert into public.conversation_reports(conversation_id,reporter_id,reason,details)
  values(p_conversation_id,auth.uid(),p_reason,coalesce(p_details,'')) returning id into v_id;
  insert into public.conversation_security_audit(conversation_id,actor_id,action,details)
  values(p_conversation_id,auth.uid(),'conversation_reported',jsonb_build_object('report_id',v_id,'reason',p_reason));
  return v_id;
end $$;

revoke all on function public.search_conversation_addable_users(uuid,text) from public;
revoke all on function public.add_conversation_member(uuid,uuid) from public;
revoke all on function public.report_conversation(uuid,text,text) from public;
grant execute on function public.search_conversation_addable_users(uuid,text) to authenticated;
grant execute on function public.add_conversation_member(uuid,uuid) to authenticated;
grant execute on function public.report_conversation(uuid,text,text) to authenticated;

commit;
