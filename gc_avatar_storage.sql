-- GC avatar storage setup
-- Run in Supabase Dashboard → SQL Editor → New query → paste → Run.
-- The bucket is public so profile photos can load without exposing auth data.
-- Uploads are restricted to the signed-in user's own UUID folder.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'gc-avatars',
  'gc-avatars',
  true,
  5242880,
  array['image/jpeg', 'image/png', 'image/webp', 'image/heic', 'image/heif']::text[]
)
on conflict (id) do update set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

-- Public profile photos can be read by anyone with the URL.
drop policy if exists "GC avatar images are publicly readable" on storage.objects;
create policy "GC avatar images are publicly readable"
  on storage.objects
  for select
  to public
  using (bucket_id = 'gc-avatars');

-- A signed-in user can upload only inside their own folder.
drop policy if exists "GC users upload their own avatar" on storage.objects;
create policy "GC users upload their own avatar"
  on storage.objects
  for insert
  to authenticated
  with check (
    bucket_id = 'gc-avatars'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

-- A signed-in user can replace only objects in their own folder.
drop policy if exists "GC users update their own avatar" on storage.objects;
create policy "GC users update their own avatar"
  on storage.objects
  for update
  to authenticated
  using (
    bucket_id = 'gc-avatars'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  )
  with check (
    bucket_id = 'gc-avatars'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );
