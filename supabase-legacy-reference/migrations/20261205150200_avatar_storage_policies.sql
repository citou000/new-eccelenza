update storage.buckets
set allowed_mime_types = array['image/jpeg', 'image/png']
where id = 'avatar'
;
create policy "Users can read their own avatar"
on storage.objects
for select
to authenticated
using (
  bucket_id = 'avatar'
  and (storage.foldername(name))[1] = (select auth.uid())::text
)
;
create policy "Users can upload their own avatar"
on storage.objects
for insert
to authenticated
with check (
  bucket_id = 'avatar'
  and (storage.foldername(name))[1] = (select auth.uid())::text
)
;
create policy "Users can update their own avatar"
on storage.objects
for update
to authenticated
using (
  bucket_id = 'avatar'
  and (storage.foldername(name))[1] = (select auth.uid())::text
)
with check (
  bucket_id = 'avatar'
  and (storage.foldername(name))[1] = (select auth.uid())::text
)
