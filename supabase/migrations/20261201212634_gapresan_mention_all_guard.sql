create or replace function private.enforce_channel_admin_posting()
returns trigger
language plpgsql
security definer
set search_path = public, private
as $function$
declare
  v_type text;
  v_permission public.conversation_permission_v2;
begin
  select type into v_type from public.conversations where id=new.conversation_id;
  if v_type='channel' then
    v_permission := case
      when lower(coalesce(new.message_type,'text')) in ('text','system')
        then 'SEND_MESSAGE'::public.conversation_permission_v2
      else 'SEND_MEDIA'::public.conversation_permission_v2
    end;
    if not private.has_conversation_permission(new.conversation_id,v_permission,new.sender_id) then
      raise exception using errcode='42501',message='channel_posting_admin_only';
    end if;
  end if;
  if v_type in ('group','channel')
     and coalesce(new.body,'') ~* '(^|[[:space:]])@(all|everyone)([[:space:]]|$)'
     and not public.has_conversation_permission(new.conversation_id,'mention_all',new.sender_id) then
    raise exception using errcode='42501',message='mention_all_permission_denied';
  end if;
  return new;
end;
$function$;
