-- GC posts and reels
-- Run once in the Supabase SQL Editor. Media is stored privately; access is
-- controlled by the same profile-visibility rule used by GC profiles.

create table if not exists public.gc_content_posts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  content_type text not null check (content_type in ('post', 'reel')),
  caption text not null default '' check (char_length(caption) <= 2200),
  media_path text,
  media_mime_type text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint gc_content_media_required check (
    (content_type = 'post') or (content_type = 'reel' and media_path is not null)
  )
);

create index if not exists gc_content_posts_feed_idx
  on public.gc_content_posts (content_type, created_at desc);
create index if not exists gc_content_posts_user_idx
  on public.gc_content_posts (user_id, created_at desc);

create table if not exists public.gc_content_likes (
  post_id uuid not null references public.gc_content_posts(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (post_id, user_id)
);

create table if not exists public.gc_content_comments (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.gc_content_posts(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  body text not null check (char_length(trim(body)) between 1 and 1000),
  created_at timestamptz not null default now()
);
create index if not exists gc_content_comments_post_idx
  on public.gc_content_comments (post_id, created_at asc);

create table if not exists public.gc_content_bookmarks (
  post_id uuid not null references public.gc_content_posts(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (post_id, user_id)
);

alter table public.gc_content_posts enable row level security;
alter table public.gc_content_likes enable row level security;
alter table public.gc_content_comments enable row level security;
alter table public.gc_content_bookmarks enable row level security;

drop policy if exists "gc_content_posts_read_visible" on public.gc_content_posts;
create policy "gc_content_posts_read_visible" on public.gc_content_posts
  for select to authenticated
  using (public.gc_can_view_profile_content(user_id));

drop policy if exists "gc_content_posts_insert_own" on public.gc_content_posts;
create policy "gc_content_posts_insert_own" on public.gc_content_posts
  for insert to authenticated
  with check (auth.uid() = user_id);

drop policy if exists "gc_content_posts_update_own" on public.gc_content_posts;
create policy "gc_content_posts_update_own" on public.gc_content_posts
  for update to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

drop policy if exists "gc_content_posts_delete_own" on public.gc_content_posts;
create policy "gc_content_posts_delete_own" on public.gc_content_posts
  for delete to authenticated
  using (auth.uid() = user_id);

drop policy if exists "gc_content_likes_read_visible" on public.gc_content_likes;
create policy "gc_content_likes_read_visible" on public.gc_content_likes
  for select to authenticated
  using (exists (
    select 1 from public.gc_content_posts p
    where p.id = post_id and public.gc_can_view_profile_content(p.user_id)
  ));

drop policy if exists "gc_content_likes_insert_own" on public.gc_content_likes;
create policy "gc_content_likes_insert_own" on public.gc_content_likes
  for insert to authenticated with check (
    auth.uid() = user_id and exists (
      select 1 from public.gc_content_posts p
      where p.id = post_id and public.gc_can_view_profile_content(p.user_id)
    )
  );

drop policy if exists "gc_content_likes_delete_own" on public.gc_content_likes;
create policy "gc_content_likes_delete_own" on public.gc_content_likes
  for delete to authenticated using (auth.uid() = user_id);

drop policy if exists "gc_content_comments_read_visible" on public.gc_content_comments;
create policy "gc_content_comments_read_visible" on public.gc_content_comments
  for select to authenticated
  using (exists (
    select 1 from public.gc_content_posts p
    where p.id = post_id and public.gc_can_view_profile_content(p.user_id)
  ));

drop policy if exists "gc_content_comments_insert_own" on public.gc_content_comments;
create policy "gc_content_comments_insert_own" on public.gc_content_comments
  for insert to authenticated with check (
    auth.uid() = user_id and exists (
      select 1 from public.gc_content_posts p
      where p.id = post_id and public.gc_can_view_profile_content(p.user_id)
    )
  );

drop policy if exists "gc_content_comments_delete_own" on public.gc_content_comments;
create policy "gc_content_comments_delete_own" on public.gc_content_comments
  for delete to authenticated using (auth.uid() = user_id);

drop policy if exists "gc_content_bookmarks_read_own" on public.gc_content_bookmarks;
create policy "gc_content_bookmarks_read_own" on public.gc_content_bookmarks
  for select to authenticated using (auth.uid() = user_id);

drop policy if exists "gc_content_bookmarks_insert_own" on public.gc_content_bookmarks;
create policy "gc_content_bookmarks_insert_own" on public.gc_content_bookmarks
  for insert to authenticated with check (
    auth.uid() = user_id and exists (
      select 1 from public.gc_content_posts p
      where p.id = post_id and public.gc_can_view_profile_content(p.user_id)
    )
  );

drop policy if exists "gc_content_bookmarks_delete_own" on public.gc_content_bookmarks;
create policy "gc_content_bookmarks_delete_own" on public.gc_content_bookmarks
  for delete to authenticated using (auth.uid() = user_id);

grant select, insert, update, delete on public.gc_content_posts to authenticated;
grant select, insert, delete on public.gc_content_likes to authenticated;
grant select, insert, delete on public.gc_content_comments to authenticated;
grant select, insert, delete on public.gc_content_bookmarks to authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
  ('gc-post-media', 'gc-post-media', false, 26214400, array['image/jpeg','image/png','image/webp','image/gif']),
  ('gc-reel-media', 'gc-reel-media', false, 52428800, array['video/mp4','video/webm','video/quicktime'])
on conflict (id) do update set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "gc_post_media_upload_own" on storage.objects;
create policy "gc_post_media_upload_own" on storage.objects
  for insert to authenticated with check (
    bucket_id = 'gc-post-media' and (storage.foldername(name))[1] = auth.uid()::text
  );
drop policy if exists "gc_post_media_read_visible" on storage.objects;
create policy "gc_post_media_read_visible" on storage.objects
  for select to authenticated using (
    bucket_id = 'gc-post-media' and exists (
      select 1 from public.gc_content_posts p
      where p.media_path = name and public.gc_can_view_profile_content(p.user_id)
    )
  );
drop policy if exists "gc_post_media_delete_own" on storage.objects;
create policy "gc_post_media_delete_own" on storage.objects
  for delete to authenticated using (
    bucket_id = 'gc-post-media' and (storage.foldername(name))[1] = auth.uid()::text
  );

drop policy if exists "gc_reel_media_upload_own" on storage.objects;
create policy "gc_reel_media_upload_own" on storage.objects
  for insert to authenticated with check (
    bucket_id = 'gc-reel-media' and (storage.foldername(name))[1] = auth.uid()::text
  );
drop policy if exists "gc_reel_media_read_visible" on storage.objects;
create policy "gc_reel_media_read_visible" on storage.objects
  for select to authenticated using (
    bucket_id = 'gc-reel-media' and exists (
      select 1 from public.gc_content_posts p
      where p.media_path = name and public.gc_can_view_profile_content(p.user_id)
    )
  );
drop policy if exists "gc_reel_media_delete_own" on storage.objects;
create policy "gc_reel_media_delete_own" on storage.objects
  for delete to authenticated using (
    bucket_id = 'gc-reel-media' and (storage.foldername(name))[1] = auth.uid()::text
  );
