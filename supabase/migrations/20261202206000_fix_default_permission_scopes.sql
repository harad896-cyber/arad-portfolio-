create or replace function private.default_role_permission(
  p_type text,p_role text,p_permission text,p_settings public.conversation_settings
) returns boolean
language plpgsql
immutable
set search_path=''
as $$
begin
  if p_role='owner' then return true; end if;
  if p_type='channel' then
    if p_permission in ('send_messages','send_media','add_members','remove_members','create_invite_link',
      'revoke_invite_link','pin_messages','delete_messages','edit_group_info','approve_join') then
      return p_role='admin';
    end if;
    if p_permission in ('mute_members','ban_members') then return p_role='admin'; end if;
    if p_permission='view_members' then return p_role in ('admin','moderator','subscriber'); end if;
    if p_permission='react' then
      if not coalesce(p_settings.allow_reactions,false) or p_settings.who_can_react='owner_only' then return false; end if;
      if p_settings.who_can_react='admins_only' then return p_role='admin'; end if;
      return p_role in ('admin','moderator','subscriber');
    end if;
    if p_permission='comment' then
      if not coalesce(p_settings.comments_enabled,false) or p_settings.who_can_comment='owner_only' then return false; end if;
      if p_settings.who_can_comment='admins_only' then return p_role='admin'; end if;
      return p_role in ('admin','moderator','subscriber');
    end if;
    return false;
  end if;
  if p_type='group' then
    if p_permission in ('send_messages','send_media') then return p_settings.who_can_send_messages='all_members' or p_role in ('admin','owner'); end if;
    if p_permission='add_members' then return p_settings.who_can_add_members='all_members' or p_role in ('admin','owner'); end if;
    if p_permission='create_invite_link' then return p_settings.who_can_create_invite_link='all_members' or p_role in ('admin','owner'); end if;
    if p_permission='pin_messages' then return p_settings.who_can_pin='all_members' or p_role in ('admin','owner'); end if;
    if p_permission='edit_group_info' then return p_settings.who_can_edit_info='all_members' or p_role in ('admin','owner'); end if;
    if p_permission='view_members' then return true; end if;
    if p_permission='react' then
      if not coalesce(p_settings.allow_reactions,false) or p_settings.who_can_react='owner_only' then return false; end if;
      if p_settings.who_can_react='admins_only' then return p_role in ('admin','owner'); end if;
      return true;
    end if;
    if p_permission='comment' then return false; end if;
    if p_permission='delete_messages' then return p_role in ('admin','owner'); end if;
    if p_permission in ('remove_members','ban_members','mute_members','revoke_invite_link','approve_join') then return p_role in ('admin','owner'); end if;
    if p_permission='mention_all' then return p_role in ('admin','owner','moderator'); end if;
  end if;
  return false;
end;
$$;