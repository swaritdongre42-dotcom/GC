-- GC pre-launch safety and notification controls.
-- Apply after gc_profiles.sql, gc_content.sql, gc_content_notifications.sql,
-- gc_social_messaging.sql, gc_stories.sql and gc_account_privacy_blocks_shared_themes.sql.

begin;

create table if not exists public.gc_user_mutes (
  muter_id uuid not null references public.profiles(id) on delete cascade,
  muted_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (muter_id, muted_id),
  constraint gc_user_mutes_not_self check (muter_id <> muted_id)
);

create index if not exists gc_user_mutes_muted_idx
  on public.gc_user_mutes (muted_id, muter_id);

alter table public.gc_user_mutes enable row level security;
revoke all on public.gc_user_mutes from anon, authenticated;
grant select, insert, delete on public.gc_user_mutes to authenticated;

drop policy if exists "GC users read their own mute list" on public.gc_user_mutes;
create policy "GC users read their own mute list"
  on public.gc_user_mutes for select to authenticated
  using (muter_id = auth.uid());

drop policy if exists "GC users mute accounts" on public.gc_user_mutes;
create policy "GC users mute accounts"
  on public.gc_user_mutes for insert to authenticated
  with check (
    muter_id = auth.uid()
    and muted_id <> auth.uid()
    and exists (select 1 from public.profiles p where p.id = muted_id)
  );

drop policy if exists "GC users unmute accounts" on public.gc_user_mutes;
create policy "GC users unmute accounts"
  on public.gc_user_mutes for delete to authenticated
  using (muter_id = auth.uid());

create table if not exists public.gc_content_reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references public.profiles(id) on delete cascade,
  target_user_id uuid references public.profiles(id) on delete set null,
  post_id uuid references public.gc_content_posts(id) on delete set null,
  story_id uuid references public.gc_stories(id) on delete set null,
  reason text not null check (
    reason in ('spam', 'harassment', 'impersonation', 'inappropriate_content', 'other')
  ),
  details text not null default '' check (char_length(details) <= 1000),
  created_at timestamptz not null default now(),
  review_status text not null default 'pending'
    check (review_status in ('pending', 'reviewing', 'resolved', 'dismissed')),
  constraint gc_content_reports_has_target
    check (target_user_id is not null or post_id is not null or story_id is not null),
  constraint gc_content_reports_not_self
    check (target_user_id is null or target_user_id <> reporter_id)
);

create index if not exists gc_content_reports_pending_idx
  on public.gc_content_reports (review_status, created_at desc);

alter table public.gc_content_reports enable row level security;
revoke all on public.gc_content_reports from anon, authenticated;
revoke insert on public.gc_content_reports from authenticated;
grant insert (reporter_id, target_user_id, post_id, story_id, reason, details)
  on public.gc_content_reports to authenticated;

drop policy if exists "GC users submit reports" on public.gc_content_reports;
create policy "GC users submit reports"
  on public.gc_content_reports for insert to authenticated
  with check (
    reporter_id = auth.uid()
    and review_status = 'pending'
    and (target_user_id is not null or post_id is not null or story_id is not null)
    and (
      post_id is null
      or exists (
        select 1
        from public.gc_content_posts p
        where p.id = post_id
          and (target_user_id is null or p.user_id = target_user_id)
      )
    )
    and (
      story_id is null
      or exists (
        select 1
        from public.gc_stories s
        where s.id = story_id
          and (target_user_id is null or s.user_id = target_user_id)
      )
    )
  );

create table if not exists public.gc_notification_preferences (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  content_likes_enabled boolean not null default true,
  content_comments_enabled boolean not null default true,
  updated_at timestamptz not null default now()
);

alter table public.gc_notification_preferences enable row level security;
revoke all on public.gc_notification_preferences from anon, authenticated;
grant select, insert, update on public.gc_notification_preferences to authenticated;

drop policy if exists "GC users read their notification preferences" on public.gc_notification_preferences;
create policy "GC users read their notification preferences"
  on public.gc_notification_preferences for select to authenticated
  using (user_id = auth.uid());

drop policy if exists "GC users create their notification preferences" on public.gc_notification_preferences;
create policy "GC users create their notification preferences"
  on public.gc_notification_preferences for insert to authenticated
  with check (user_id = auth.uid());

drop policy if exists "GC users update their notification preferences" on public.gc_notification_preferences;
create policy "GC users update their notification preferences"
  on public.gc_notification_preferences for update to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

-- Respect notification preferences at creation time so disabled events are not
-- inserted into the inbox or the unread indicator stream.
create or replace function public.gc_notify_content_like()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  insert into public.gc_content_notifications (
    recipient_id, actor_id, post_id, event_type
  )
  select p.user_id, new.user_id, p.id, 'like'
  from public.gc_content_posts p
  left join public.gc_notification_preferences pref on pref.user_id = p.user_id
  where p.id = new.post_id
    and p.user_id <> new.user_id
    and coalesce(pref.content_likes_enabled, true);
  return new;
end;
$$;

create or replace function public.gc_notify_content_comment()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  insert into public.gc_content_notifications (
    recipient_id, actor_id, post_id, event_type, comment_preview
  )
  select p.user_id, new.user_id, p.id, 'comment', left(trim(new.body), 180)
  from public.gc_content_posts p
  left join public.gc_notification_preferences pref on pref.user_id = p.user_id
  where p.id = new.post_id
    and p.user_id <> new.user_id
    and coalesce(pref.content_comments_enabled, true);
  return new;
end;
$$;

notify pgrst, 'reload schema';
commit;
