begin;

create or replace function public.set_group_posting_rules(
  p_conversation_id uuid,
  p_allow_member_text boolean,
  p_allow_member_media boolean,
  p_allow_member_stickers_gifs boolean
) returns void language plpgsql security definer set search_path='public','private'
as $$
declare v_role text;
begin
  v_role:=public.conversation_actor_role(p_conversation_id,auth.uid());
  if v_role not in ('owner','admin') or
     not private.has_conversation_permission(
       p_conversation_id,'EDIT_GROUP_INFO'::public.conversation_permission_v2,auth.uid()
     ) then
    raise exception using errcode='42501',message='group_settings_not_permitted';
  end if;
  if not exists(select 1 from public.conversations where id=p_conversation_id and type='group') then
    raise exception using errcode='22023',message='group_not_found';
  end if;
  update public.conversations set
    group_allow_member_text=coalesce(p_allow_member_text,true),
    group_allow_member_media=coalesce(p_allow_member_media,true),
    group_allow_member_stickers_gifs=coalesce(p_allow_member_stickers_gifs,true),
    only_admins_can_post=not (
      coalesce(p_allow_member_text,true)
      or coalesce(p_allow_member_media,true)
      or coalesce(p_allow_member_stickers_gifs,true)
    )
  where id=p_conversation_id;
  insert into public.group_audit_logs(conversation_id,actor_id,action,details)
  values(p_conversation_id,auth.uid(),'group_posting_rules_changed',
    jsonb_build_object('allow_member_text',p_allow_member_text,
      'allow_member_media',p_allow_member_media,
      'allow_member_stickers_gifs',p_allow_member_stickers_gifs));
  insert into public.conversation_security_audit(conversation_id,actor_id,action,details)
  values(p_conversation_id,auth.uid(),'group_posting_rules_changed',
    jsonb_build_object('allow_member_text',p_allow_member_text,
      'allow_member_media',p_allow_member_media,
      'allow_member_stickers_gifs',p_allow_member_stickers_gifs));
end $$;

revoke all on function public.set_group_posting_rules(uuid,boolean,boolean,boolean) from public,anon;
grant execute on function public.set_group_posting_rules(uuid,boolean,boolean,boolean) to authenticated;

commit;
