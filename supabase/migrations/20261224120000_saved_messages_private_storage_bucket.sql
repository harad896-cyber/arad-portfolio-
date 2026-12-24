-- Private per-account storage for files attached directly to Saved Messages.
-- Every object must live below the authenticated user's UUID folder.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('saved-messages', 'saved-messages', false, 52428800, null)
on conflict (id) do update
set public = false,
    file_size_limit = 52428800,
    allowed_mime_types = null;

drop policy if exists "saved_messages_storage_select_own" on storage.objects;
create policy "saved_messages_storage_select_own"
on storage.objects for select to authenticated
using (
  bucket_id = 'saved-messages'
  and (storage.foldername(name))[1] = auth.uid()::text
);

drop policy if exists "saved_messages_storage_insert_own" on storage.objects;
create policy "saved_messages_storage_insert_own"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'saved-messages'
  and (storage.foldername(name))[1] = auth.uid()::text
);

drop policy if exists "saved_messages_storage_update_own" on storage.objects;
create policy "saved_messages_storage_update_own"
on storage.objects for update to authenticated
using (
  bucket_id = 'saved-messages'
  and (storage.foldername(name))[1] = auth.uid()::text
)
with check (
  bucket_id = 'saved-messages'
  and (storage.foldername(name))[1] = auth.uid()::text
);

drop policy if exists "saved_messages_storage_delete_own" on storage.objects;
create policy "saved_messages_storage_delete_own"
on storage.objects for delete to authenticated
using (
  bucket_id = 'saved-messages'
  and (storage.foldername(name))[1] = auth.uid()::text
);
