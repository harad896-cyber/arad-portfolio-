alter table public.user_settings
  add column if not exists outgoing_bubble_color text not null default 'teal';

do $$
begin
  if not exists (
    select 1
    from pg_constraint
    where conrelid = 'public.user_settings'::regclass
      and conname = 'user_settings_outgoing_bubble_color_check'
  ) then
    alter table public.user_settings
      add constraint user_settings_outgoing_bubble_color_check
      check (outgoing_bubble_color in ('teal', 'blue', 'purple', 'orange'));
  end if;
end
$$;
