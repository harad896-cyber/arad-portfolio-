begin;

-- Preserve legacy groups that already had the global admin-only switch enabled.
update public.conversations
set group_allow_member_text=false,
    group_allow_member_media=false,
    group_allow_member_stickers_gifs=false
where type='group' and only_admins_can_post=true
  and group_allow_member_text=true
  and group_allow_member_media=true
  and group_allow_member_stickers_gifs=true;

create or replace function private.enforce_conversation_posting_rules()
returns trigger language plpgsql security definer set search_path=''
as $$
declare
  v_type text;
  v_role text;
  v_group_text boolean;
  v_group_media boolean;
  v_group_stickers boolean;
  v_channel_mode text;
  v_kind text:=lower(coalesce(new.message_type,'text'));
  v_actor uuid:=auth.uid();
begin
  if current_setting('request.jwt.claim.role',true)='service_role' then return new; end if;
  if v_actor is null or new.sender_id is distinct from v_actor then
    raise exception using errcode='42501',message='message_sender_mismatch';
  end if;
  select c.type,c.group_allow_member_text,c.group_allow_member_media,
         c.group_allow_member_stickers_gifs,c.channel_mode
    into v_type,v_group_text,v_group_media,v_group_stickers,v_channel_mode
    from public.conversations c where c.id=new.conversation_id;
  if not found then raise exception using errcode='42501',message='conversation_not_found'; end if;
  if v_type in ('group','channel') then
    v_role:=public.conversation_actor_role(new.conversation_id,v_actor);
    if v_role is null then raise exception using errcode='42501',message='not_a_conversation_member'; end if;
    if v_type='channel' then
      if coalesce(v_channel_mode,'one_way')='one_way'
         and coalesce(v_role,'') not in ('owner','admin') then
        raise exception using errcode='42501',message='channel_admins_only';
      end if;
    elsif coalesce(v_role,'') not in ('owner','admin') then
      if v_kind in ('sticker','stickers','gif','giphy','animation')
         and not coalesce(v_group_stickers,true) then
        raise exception using errcode='42501',message='group_stickers_gifs_locked';
      elsif v_kind in ('image','photo','video','short_video','audio','voice','file','document','attachment')
         and not coalesce(v_group_media,true) then
        raise exception using errcode='42501',message='group_media_locked';
      elsif v_kind not in ('sticker','stickers','gif','giphy','animation',
                           'image','photo','video','short_video','audio','voice','file','document','attachment')
         and not coalesce(v_group_text,true) then
        raise exception using errcode='42501',message='group_messages_locked';
      end if;
    end if;
  end if;
  return new;
end $$;
revoke all on function private.enforce_conversation_posting_rules() from public,anon,authenticated;

commit;
