begin;

alter table public.conversations
  add column if not exists group_protect_content boolean not null default false,
  add column if not exists group_hide_members boolean not null default false;

create or replace function public.update_group_display_settings(
  p_conversation_id uuid,
  p_protect_content boolean,
  p_hide_members boolean
) returns void
language plpgsql
security definer
set search_path='public','private'
as $$
declare
  uid uuid := auth.uid();
begin
  if uid is null then
    raise exception using errcode='42501', message='not_authenticated';
  end if;

  if not exists (
    select 1 from public.conversations c
    where c.id=p_conversation_id
      and c.type='group'
      and c.created_by=uid
  ) then
    raise exception using errcode='42501', message='group_owner_only';
  end if;

  update public.conversations
  set group_protect_content=coalesce(p_protect_content,false),
      group_hide_members=coalesce(p_hide_members,false)
  where id=p_conversation_id and type='group';

  insert into public.group_audit_logs(conversation_id,actor_id,action,details)
  values (
    p_conversation_id, uid, 'group_display_settings_updated',
    jsonb_build_object(
      'group_protect_content',coalesce(p_protect_content,false),
      'group_hide_members',coalesce(p_hide_members,false)
    )
  );
end;
$$;

revoke all on function public.update_group_display_settings(uuid,boolean,boolean) from public, anon;
grant execute on function public.update_group_display_settings(uuid,boolean,boolean) to authenticated;

commit;
