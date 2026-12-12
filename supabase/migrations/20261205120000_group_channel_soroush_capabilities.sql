begin;

-- Additive, backward-compatible settings. Existing groups/channels keep their
-- current behavior until an owner explicitly changes these values.
alter table public.conversations
  add column if not exists group_allow_member_text boolean not null default true,
  add column if not exists group_allow_member_media boolean not null default true,
  add column if not exists group_allow_member_stickers_gifs boolean not null default true,
  add column if not exists channel_mode text not null default 'one_way',
  add column if not exists channel_id text,
  add column if not exists external_mapping_enabled boolean not null default false;

do $$
begin
  if not exists (select 1 from pg_constraint where conname='conversations_channel_mode_check') then
    alter table public.conversations add constraint conversations_channel_mode_check
      check (channel_mode in ('one_way','two_way'));
  end if;
  if not exists (select 1 from pg_constraint where conname='conversations_channel_id_format_check') then
    alter table public.conversations add constraint conversations_channel_id_format_check
      check (channel_id is null or channel_id ~ '^[a-z0-9._]{6,64}$');
  end if;
end $$;

create unique index if not exists conversations_channel_id_unique
  on public.conversations(channel_id) where channel_id is not null and type='channel';

-- Group capacity: serialize concurrent joins so two simultaneous inserts
-- cannot exceed the 500-member limit.
create or replace function private.enforce_group_member_capacity()
returns trigger language plpgsql security definer set search_path=''
as $$
declare v_type text; v_count integer;
begin
  select c.type into v_type from public.conversations c where c.id=new.conversation_id;
  if v_type='group' then
    perform pg_advisory_xact_lock(hashtextextended(new.conversation_id::text, 500));
    select count(*) into v_count from public.conversation_members
      where conversation_id=new.conversation_id;
    if v_count >= 500 then
      raise exception using errcode='23514', message='group_member_limit_reached';
    end if;
  end if;
  return new;
end $$;

drop trigger if exists a_enforce_group_member_capacity on public.conversation_members;
create trigger a_enforce_group_member_capacity
before insert on public.conversation_members
for each row execute function private.enforce_group_member_capacity();
revoke all on function private.enforce_group_member_capacity() from public,anon,authenticated;

-- The database remains authoritative for all posting paths.
create or replace function private.enforce_conversation_posting_rules()
returns trigger language plpgsql security definer set search_path=''
as $$
declare
  v_type text;
  v_role text;
  v_only_admins boolean;
  v_group_text boolean;
  v_group_media boolean;
  v_group_stickers boolean;
  v_channel_mode text;
  v_kind text := lower(coalesce(new.message_type,'text'));
  v_actor uuid := auth.uid();
begin
  if current_setting('request.jwt.claim.role', true)='service_role' then
    return new;
  end if;
  if v_actor is null or new.sender_id is distinct from v_actor then
    raise exception using errcode='42501',message='message_sender_mismatch';
  end if;

  select c.type,c.only_admins_can_post,c.group_allow_member_text,
         c.group_allow_member_media,c.group_allow_member_stickers_gifs,c.channel_mode
    into v_type,v_only_admins,v_group_text,v_group_media,v_group_stickers,v_channel_mode
    from public.conversations c where c.id=new.conversation_id;
  if not found then
    raise exception using errcode='42501',message='conversation_not_found';
  end if;

  if v_type in ('group','channel') then
    v_role:=public.conversation_actor_role(new.conversation_id,v_actor);
    if v_role is null then
      raise exception using errcode='42501',message='not_a_conversation_member';
    end if;

    if v_type='channel' then
      if coalesce(v_channel_mode,'one_way')='one_way'
         and coalesce(v_role,'') not in ('owner','admin') then
        raise exception using errcode='42501',message='channel_admins_only';
      end if;
    else
      if coalesce(v_role,'') not in ('owner','admin') then
        if coalesce(v_only_admins,false) then
          raise exception using errcode='42501',message='group_admins_only';
        end if;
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
  end if;
  return new;
end $$;

drop trigger if exists messages_channel_admin_only on public.messages;
drop trigger if exists a_enforce_channel_admin_only on public.messages;
drop trigger if exists messages_group_admin_only on public.messages;
drop trigger if exists a_enforce_conversation_posting_rules on public.messages;
create trigger a_enforce_conversation_posting_rules
before insert on public.messages
for each row execute function private.enforce_conversation_posting_rules();
revoke all on function private.enforce_conversation_posting_rules() from public,anon,authenticated;

-- One atomic, audited settings operation for the three independent group locks.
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
  if v_role not in ('owner','admin') then
    raise exception using errcode='42501',message='group_admins_only';
  end if;
  if not exists(select 1 from public.conversations where id=p_conversation_id and type='group') then
    raise exception using errcode='22023',message='group_not_found';
  end if;
  update public.conversations set
    group_allow_member_text=coalesce(p_allow_member_text,true),
    group_allow_member_media=coalesce(p_allow_member_media,true),
    group_allow_member_stickers_gifs=coalesce(p_allow_member_stickers_gifs,true),
    only_admins_can_post=not (coalesce(p_allow_member_text,true)
      and coalesce(p_allow_member_media,true)
      and coalesce(p_allow_member_stickers_gifs,true))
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

-- Channel identity, direction and external mapping are owner-only controls.
create or replace function public.set_channel_publication_settings(
  p_conversation_id uuid,
  p_channel_id text,
  p_channel_mode text,
  p_external_mapping_enabled boolean
) returns void language plpgsql security definer set search_path='public','private'
as $$
declare v_owner uuid; v_actor uuid:=auth.uid(); v_id text:=lower(trim(coalesce(p_channel_id,'')));
begin
  select created_by into v_owner from public.conversations
    where id=p_conversation_id and type='channel' for update;
  if not found then raise exception using errcode='22023',message='channel_not_found'; end if;
  if v_actor is null or v_actor<>v_owner then
    raise exception using errcode='42501',message='channel_owner_only';
  end if;
  if v_id !~ '^[a-z0-9._]{6,64}$' then
    raise exception using errcode='22023',message='invalid_channel_id';
  end if;
  if p_channel_mode not in ('one_way','two_way') then
    raise exception using errcode='22023',message='invalid_channel_mode';
  end if;
  update public.conversations set channel_id=v_id,
    channel_mode=p_channel_mode,
    external_mapping_enabled=coalesce(p_external_mapping_enabled,false),
    only_admins_can_post=(p_channel_mode='one_way')
    where id=p_conversation_id;
  insert into public.group_audit_logs(conversation_id,actor_id,action,details)
  values(p_conversation_id,v_actor,'channel_publication_settings_changed',
    jsonb_build_object('channel_id',v_id,'channel_mode',p_channel_mode,
      'external_mapping_enabled',coalesce(p_external_mapping_enabled,false)));
  insert into public.conversation_security_audit(conversation_id,actor_id,action,details)
  values(p_conversation_id,v_actor,'channel_publication_settings_changed',
    jsonb_build_object('channel_id',v_id,'channel_mode',p_channel_mode,
      'external_mapping_enabled',coalesce(p_external_mapping_enabled,false)));
end $$;
revoke all on function public.set_channel_publication_settings(uuid,text,text,boolean) from public,anon;
grant execute on function public.set_channel_publication_settings(uuid,text,text,boolean) to authenticated;

commit;
