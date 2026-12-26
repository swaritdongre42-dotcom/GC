-- GC Stories
-- Apply after gc_profiles.sql, gc_social_messaging.sql and
-- gc_account_privacy_blocks_shared_themes.sql.
-- Stories are visible only when the owner's current profile privacy rules allow
-- the viewer, and they stop appearing after 24 hours.

begin;

create table if not exists public.gc_stories (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  media_path text not null,
  media_mime_type text not null,
  caption text not null default '' check (char_length(caption) <= 700),
  overlays jsonb not null default '[]'::jsonb,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now() + interval '24 hours'),
  constraint gc_stories_media_type check (
    media_mime_type like 'image/%' or media_mime_type like 'video/%'
  ),
  constraint gc_stories_expiry_window check (
    expires_at > created_at and expires_at <= created_at + interval '24 hours'
  ),
  constraint gc_stories_overlays_array check (jsonb_typeof(overlays) = 'array')
);

-- Keep expiry checks in the query/RLS policy. A moving expression such as
-- now() cannot be used in a PostgreSQL partial-index predicate.
create index if not exists gc_stories_active_feed_idx
  on public.gc_stories (expires_at, created_at desc);

create index if not exists gc_stories_owner_active_idx
  on public.gc_stories (user_id, expires_at, created_at desc);

create table if not exists public.gc_story_views (
  story_id uuid not null references public.gc_stories(id) on delete cascade,
  viewer_id uuid not null references public.profiles(id) on delete cascade,
  viewed_at timestamptz not null default now(),
  primary key (story_id, viewer_id)
);

create index if not exists gc_story_views_viewer_idx
  on public.gc_story_views (viewer_id, story_id);

alter table public.gc_stories enable row level security;
alter table public.gc_story_views enable row level security;

revoke all on public.gc_stories from anon, authenticated;
revoke all on public.gc_story_views from anon, authenticated;
grant select, insert, delete on public.gc_stories to authenticated;
grant select, insert on public.gc_story_views to authenticated;

drop policy if exists "GC viewers read available stories" on public.gc_stories;
create policy "GC viewers read available stories"
  on public.gc_stories for select to authenticated
  using (
    expires_at > now()
    and public.gc_can_view_profile_content(user_id)
  );

drop policy if exists "GC users create their own stories" on public.gc_stories;
create policy "GC users create their own stories"
  on public.gc_stories for insert to authenticated
  with check (
    user_id = auth.uid()
    and expires_at > now()
    and expires_at <= now() + interval '24 hours'
  );

drop policy if exists "GC users delete their own stories" on public.gc_stories;
create policy "GC users delete their own stories"
  on public.gc_stories for delete to authenticated
  using (user_id = auth.uid());

drop policy if exists "GC story owners and viewers read story views" on public.gc_story_views;
create policy "GC story owners and viewers read story views"
  on public.gc_story_views for select to authenticated
  using (
    viewer_id = auth.uid()
    or exists (
      select 1 from public.gc_stories s
      where s.id = story_id and s.user_id = auth.uid()
    )
  );

drop policy if exists "GC viewers record their own story views" on public.gc_story_views;
create policy "GC viewers record their own story views"
  on public.gc_story_views for insert to authenticated
  with check (
    viewer_id = auth.uid()
    and exists (
      select 1 from public.gc_stories s
      where s.id = story_id
        and s.expires_at > now()
        and public.gc_can_view_profile_content(s.user_id)
    )
  );

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'gc-story-media',
  'gc-story-media',
  false,
  52428800,
  array[
    'image/jpeg', 'image/png', 'image/webp', 'image/gif',
    'video/mp4', 'video/webm', 'video/quicktime'
  ]::text[]
)
on conflict (id) do update set
  public = false,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "GC users upload their own story media" on storage.objects;
create policy "GC users upload their own story media"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'gc-story-media'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

drop policy if exists "GC viewers read available story media" on storage.objects;
create policy "GC viewers read available story media"
  on storage.objects for select to authenticated
  using (
    bucket_id = 'gc-story-media'
    and exists (
      select 1
      from public.gc_stories s
      where s.expires_at > now()
        and public.gc_can_view_profile_content(s.user_id)
        and (
          s.media_path = name
          or exists (
            select 1
            from jsonb_array_elements(coalesce(s.overlays, '[]'::jsonb)) as layer(value)
            where layer.value ->> 'type' = 'image'
              and layer.value ->> 'mediaPath' = name
          )
        )
    )
  );

drop policy if exists "GC users delete their own story media" on storage.objects;
create policy "GC users delete their own story media"
  on storage.objects for delete to authenticated
  using (
    bucket_id = 'gc-story-media'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

notify pgrst, 'reload schema';
commit;
