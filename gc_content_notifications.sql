-- GC in-app notifications for likes and comments on posts and reels.
-- Run once in the Supabase SQL Editor after gc_content.sql.

create table if not exists public.gc_content_notifications (
  id uuid primary key default gen_random_uuid(),
  recipient_id uuid not null references public.profiles(id) on delete cascade,
  actor_id uuid not null references public.profiles(id) on delete cascade,
  post_id uuid not null references public.gc_content_posts(id) on delete cascade,
  event_type text not null check (event_type in ('like', 'comment')),
  comment_preview text,
  created_at timestamptz not null default now(),
  read_at timestamptz,
  constraint gc_content_notifications_not_self check (recipient_id <> actor_id)
);

create index if not exists gc_content_notifications_inbox_idx
  on public.gc_content_notifications (recipient_id, created_at desc);

alter table public.gc_content_notifications enable row level security;

drop policy if exists "gc_content_notifications_read_own" on public.gc_content_notifications;
create policy "gc_content_notifications_read_own"
  on public.gc_content_notifications
  for select to authenticated
  using (auth.uid() = recipient_id);

drop policy if exists "gc_content_notifications_mark_own_read" on public.gc_content_notifications;
create policy "gc_content_notifications_mark_own_read"
  on public.gc_content_notifications
  for update to authenticated
  using (auth.uid() = recipient_id)
  with check (auth.uid() = recipient_id);

grant select on public.gc_content_notifications to authenticated;
grant update (read_at) on public.gc_content_notifications to authenticated;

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
  where p.id = new.post_id
    and p.user_id <> new.user_id;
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
  where p.id = new.post_id
    and p.user_id <> new.user_id;
  return new;
end;
$$;

drop trigger if exists gc_content_like_notification on public.gc_content_likes;
create trigger gc_content_like_notification
  after insert on public.gc_content_likes
  for each row execute function public.gc_notify_content_like();

drop trigger if exists gc_content_comment_notification on public.gc_content_comments;
create trigger gc_content_comment_notification
  after insert on public.gc_content_comments
  for each row execute function public.gc_notify_content_comment();

 
-- Enable live updates for the home-screen unread notification indicator.
do $$
begin
  execute 'alter publication supabase_realtime add table public.gc_content_notifications';
exception when duplicate_object then null; when undefined_object then null;
end;
$$;
