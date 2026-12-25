-- Apply the same username format and rate limit to direct profile inserts.
begin;

create or replace function public.enforce_profile_username_rate_limit()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_recent integer;
begin
  if tg_op = 'UPDATE' then
    if new.username is not distinct from old.username then return new; end if;
  end if;

  if new.username is null or trim(new.username) = '' then
    new.username := null;
    return new;
  end if;

  if auth.uid() is not null and auth.uid() <> new.id then
    raise exception 'not_authorized';
  end if;

  new.username := lower(trim(new.username));
  if new.username !~ '^[a-z0-9_]{5,32}$' then
    raise exception 'invalid_username_format';
  end if;

  select count(*) into v_recent
  from public.username_change_events
  where user_id = new.id and created_at > now() - interval '24 hours';

  if v_recent >= 5 then
    raise exception 'username_change_rate_limited';
  end if;

  insert into public.username_change_events(user_id) values (new.id);
  return new;
end
$$;

drop trigger if exists profiles_username_rate_limit_before_update on public.profiles;
drop trigger if exists profiles_username_rate_limit_before_write on public.profiles;
create trigger profiles_username_rate_limit_before_write
before insert or update of username on public.profiles
for each row execute function public.enforce_profile_username_rate_limit();

commit;
