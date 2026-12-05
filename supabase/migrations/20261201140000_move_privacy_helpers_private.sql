-- Move authorization helpers out of the exposed public schema.
begin;

create schema if not exists private;
revoke all on schema private from public, anon;
grant usage on schema private to authenticated;

alter function public.are_profile_contacts(uuid, uuid) set schema private;
alter function public.can_view_profile_field(uuid, text) set schema private;

-- The contact helper is internal to the policy helper, not a public RPC.
revoke all on function private.are_profile_contacts(uuid, uuid) from public, anon, authenticated;

create or replace function private.can_view_profile_field(p_owner uuid, p_field text)
returns boolean
language plpgsql
stable
security definer
set search_path = pg_catalog, public, private
as $$
declare
  v_visibility text;
  v_viewer uuid := auth.uid();
begin
  if v_viewer is null then return false; end if;
  if v_viewer = p_owner then return true; end if;

  select case p_field
    when 'phone_visibility' then phone_visibility
    when 'profile_photo_visibility' then profile_photo_visibility
    when 'last_seen_visibility' then last_seen_visibility
    when 'bio_visibility' then bio_visibility
    when 'links_visibility' then links_visibility
    when 'groups_visibility' then groups_visibility
    when 'calls_visibility' then calls_visibility
    when 'forwards_visibility' then forwards_visibility
    else 'nobody'
  end
  into v_visibility
  from public.user_settings
  where user_id = p_owner;

  v_visibility := coalesce(v_visibility, case
    when p_field in ('profile_photo_visibility','bio_visibility','links_visibility') then 'everybody'
    else 'contacts'
  end);

  return v_visibility = 'everybody'
    or (v_visibility = 'contacts' and private.are_profile_contacts(p_owner, v_viewer));
end;
$$;

revoke all on function private.can_view_profile_field(uuid, text) from public, anon;
grant execute on function private.can_view_profile_field(uuid, text) to authenticated;

commit;
