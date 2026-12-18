begin;

-- Message-view events are visible only to channel owners/admins through RLS.
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname='supabase_realtime'
      and schemaname='public'
      and tablename='channel_message_views'
  ) then
    alter publication supabase_realtime add table public.channel_message_views;
  end if;
end
$$;

commit;
