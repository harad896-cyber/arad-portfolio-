begin;

create or replace function public.update_group_settings(
  p_conversation_id uuid,p_title text,p_description text,p_avatar_url text,p_is_public boolean,
  p_username text,p_join_approval boolean,p_only_admins_can_post boolean,p_only_admins_can_add boolean,
  p_auto_delete_seconds integer,p_allow_reactions boolean
) returns void
language plpgsql security definer set search_path='public','private'
as $$
declare uid uuid:=auth.uid(); v_role text; current_row public.conversations%rowtype;
 clean_username text:=nullif(lower(trim(coalesce(p_username,''))),'');
 v_auto_delete_seconds integer;
begin
 if uid is null then raise exception using errcode='42501',message='not_authenticated'; end if;
 select * into current_row from public.conversations where id=p_conversation_id and type='group' for update;
 if not found then raise exception 'not_group'; end if;
 v_role:=public.conversation_actor_role(p_conversation_id,uid);
 if not private.has_conversation_permission(p_conversation_id,'EDIT_GROUP_INFO'::public.conversation_permission_v2,uid) then
  raise exception using errcode='42501',message='edit_group_not_permitted';
 end if;
 if v_role not in ('owner','admin') and (
  coalesce(p_is_public,current_row.is_public) is distinct from current_row.is_public
  or (p_username is not null and clean_username is distinct from lower(coalesce(current_row.username,'')))
  or coalesce(p_join_approval,current_row.join_approval) is distinct from current_row.join_approval
  or coalesce(p_only_admins_can_post,current_row.only_admins_can_post) is distinct from current_row.only_admins_can_post
  or coalesce(p_only_admins_can_add,current_row.only_admins_can_add) is distinct from current_row.only_admins_can_add
  or coalesce(p_auto_delete_seconds,current_row.auto_delete_seconds) is distinct from current_row.auto_delete_seconds
  or coalesce(p_allow_reactions,current_row.allow_reactions) is distinct from current_row.allow_reactions
 ) then raise exception using errcode='42501',message='security_settings_admin_only'; end if;
 if p_auto_delete_seconds is not null and p_auto_delete_seconds not in (0,86400,604800,2592000) then raise exception 'invalid_auto_delete_seconds'; end if;
 if coalesce(p_is_public,current_row.is_public) and clean_username is null and coalesce(current_row.username,'')='' then raise exception 'public_conversation_requires_username'; end if;
 if clean_username is not null and clean_username !~ '^[a-z0-9_]{3,32}$' then raise exception 'invalid_conversation_username'; end if;
 if clean_username is not null and exists(select 1 from public.conversations where lower(username)=clean_username and id<>p_conversation_id) then raise exception 'username_taken'; end if;
 update public.conversations set
  title=coalesce(nullif(trim(p_title),''),title),
  description=coalesce(p_description,description),
  avatar_url=coalesce(p_avatar_url,avatar_url),
  is_public=coalesce(p_is_public,is_public),
  username=case when p_username is null then username else clean_username end,
  join_approval=coalesce(p_join_approval,join_approval),
  only_admins_can_post=coalesce(p_only_admins_can_post,only_admins_can_post),
  only_admins_can_add=coalesce(p_only_admins_can_add,only_admins_can_add),
  auto_delete_seconds=coalesce(p_auto_delete_seconds,auto_delete_seconds),
  allow_reactions=coalesce(p_allow_reactions,allow_reactions)
 where id=p_conversation_id;
 if p_auto_delete_seconds is not null then
  select auto_delete_seconds into v_auto_delete_seconds from public.conversations where id=p_conversation_id;
  if coalesce(v_auto_delete_seconds,0)=0 then delete from public.message_ttl where conversation_id=p_conversation_id;
  else insert into public.message_ttl(conversation_id,ttl_seconds,enabled_by,updated_at)
   values(p_conversation_id,v_auto_delete_seconds,uid,now())
   on conflict(conversation_id) do update set ttl_seconds=excluded.ttl_seconds,enabled_by=excluded.enabled_by,updated_at=now();
  end if;
 end if;
 insert into public.group_audit_logs(conversation_id,actor_id,action,details)
 values(p_conversation_id,uid,'settings_updated',jsonb_build_object('type','group','title',p_title,'is_public',p_is_public,'username',clean_username,'join_approval',p_join_approval,'only_admins_can_post',p_only_admins_can_post,'only_admins_can_add',p_only_admins_can_add,'auto_delete_seconds',p_auto_delete_seconds,'allow_reactions',p_allow_reactions));
 insert into public.conversation_security_audit(conversation_id,actor_id,action,details)
 values(p_conversation_id,uid,'group_settings_updated',jsonb_build_object('title',p_title,'is_public',p_is_public,'username',clean_username,'join_approval',p_join_approval));
end;
$$;

create or replace function public.update_channel_settings(
  p_conversation_id uuid,p_title text,p_description text,p_avatar_url text,p_is_public boolean,
  p_username text,p_join_approval boolean,p_only_admins_can_post boolean,p_only_admins_can_add boolean,
  p_auto_delete_seconds integer,p_allow_reactions boolean
) returns void
language plpgsql security definer set search_path='public','private'
as $$
declare uid uuid:=auth.uid(); v_role text; current_row public.conversations%rowtype;
 clean_username text:=nullif(lower(trim(coalesce(p_username,''))),'');
 v_auto_delete_seconds integer;
begin
 if uid is null then raise exception using errcode='42501',message='not_authenticated'; end if;
 select * into current_row from public.conversations where id=p_conversation_id and type='channel' for update;
 if not found then raise exception 'not_channel'; end if;
 v_role:=public.conversation_actor_role(p_conversation_id,uid);
 if v_role not in ('owner','admin') or not private.has_conversation_permission(p_conversation_id,'EDIT_GROUP_INFO'::public.conversation_permission_v2,uid) then
  raise exception using errcode='42501',message='edit_channel_info_not_permitted';
 end if;
 if coalesce(p_only_admins_can_post,true)=false then raise exception 'channel_posting_admin_only'; end if;
 if coalesce(p_only_admins_can_add,true)=false then raise exception 'channel_subscriber_management_admin_only'; end if;
 if p_auto_delete_seconds is not null and p_auto_delete_seconds not in (0,86400,604800,2592000) then raise exception 'invalid_auto_delete_seconds'; end if;
 if coalesce(p_is_public,current_row.is_public) and clean_username is null and coalesce(current_row.username,'')='' then raise exception 'public_conversation_requires_username'; end if;
 if clean_username is not null and clean_username !~ '^[a-z0-9_]{3,32}$' then raise exception 'invalid_conversation_username'; end if;
 if clean_username is not null and exists(select 1 from public.conversations where lower(username)=clean_username and id<>p_conversation_id) then raise exception 'username_taken'; end if;
 update public.conversations set
  title=coalesce(nullif(trim(p_title),''),title),
  description=coalesce(p_description,description),
  avatar_url=coalesce(p_avatar_url,avatar_url),
  is_public=coalesce(p_is_public,is_public),
  username=case when p_username is null then username else clean_username end,
  join_approval=coalesce(p_join_approval,join_approval),
  only_admins_can_post=true,
  only_admins_can_add=true,
  auto_delete_seconds=coalesce(p_auto_delete_seconds,auto_delete_seconds),
  allow_reactions=coalesce(p_allow_reactions,allow_reactions)
 where id=p_conversation_id;
 if p_auto_delete_seconds is not null then
  select auto_delete_seconds into v_auto_delete_seconds from public.conversations where id=p_conversation_id;
  if coalesce(v_auto_delete_seconds,0)=0 then delete from public.message_ttl where conversation_id=p_conversation_id;
  else insert into public.message_ttl(conversation_id,ttl_seconds,enabled_by,updated_at)
   values(p_conversation_id,v_auto_delete_seconds,uid,now())
   on conflict(conversation_id) do update set ttl_seconds=excluded.ttl_seconds,enabled_by=uid,updated_at=now();
  end if;
 end if;
 insert into public.group_audit_logs(conversation_id,actor_id,action,details)
 values(p_conversation_id,uid,'settings_updated',jsonb_build_object('type','channel','title',p_title,'is_public',p_is_public,'username',clean_username,'join_approval',p_join_approval,'only_admins_can_post',true,'only_admins_can_add',true,'auto_delete_seconds',p_auto_delete_seconds,'allow_reactions',p_allow_reactions));
 insert into public.conversation_security_audit(conversation_id,actor_id,action,details)
 values(p_conversation_id,uid,'channel_settings_updated',jsonb_build_object('title',p_title,'is_public',p_is_public,'username',clean_username,'join_approval',p_join_approval));
end;
$$;

revoke all on function public.update_group_settings(uuid,text,text,text,boolean,text,boolean,boolean,boolean,integer,boolean) from public,anon;
grant execute on function public.update_group_settings(uuid,text,text,text,boolean,text,boolean,boolean,boolean,integer,boolean) to authenticated;
revoke all on function public.update_channel_settings(uuid,text,text,text,boolean,text,boolean,boolean,boolean,integer,boolean) from public,anon;
grant execute on function public.update_channel_settings(uuid,text,text,text,boolean,text,boolean,boolean,boolean,integer,boolean) to authenticated;

commit;