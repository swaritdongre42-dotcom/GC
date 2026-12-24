-- Pin up to three posts or reels on a GC profile.
-- Apply after gc_profiles.sql, gc_content.sql and
-- gc_account_privacy_blocks_shared_themes.sql.

begin;

create table if not exists public.gc_profile_pinned_posts (
  owner_id uuid not null references public.profiles(id) on delete cascade,
  post_id uuid not null references public.gc_content_posts(id) on delete cascade,
  position smallint not null check (position between 0 and 2),
  pinned_at timestamptz not null default now(),
  primary key (owner_id, post_id),
  constraint gc_profile_pinned_posts_unique_position unique (owner_id, position)
);

create index if not exists gc_profile_pinned_posts_owner_order_idx
  on public.gc_profile_pinned_posts (owner_id, position);

alter table public.gc_profile_pinned_posts enable row level security;
revoke all on public.gc_profile_pinned_posts from anon, authenticated;
grant select, insert, delete on public.gc_profile_pinned_posts to authenticated;

drop policy if exists "GC viewers read visible profile pins" on public.gc_profile_pinned_posts;
create policy "GC viewers read visible profile pins"
  on public.gc_profile_pinned_posts for select to authenticated
  using (public.gc_can_view_profile_content(owner_id));

drop policy if exists "GC users pin their own posts" on public.gc_profile_pinned_posts;
create policy "GC users pin their own posts"
  on public.gc_profile_pinned_posts for insert to authenticated
  with check (
    owner_id = auth.uid()
    and exists (
      select 1 from public.gc_content_posts p
      where p.id = post_id and p.user_id = owner_id
    )
  );

drop policy if exists "GC users unpin their own posts" on public.gc_profile_pinned_posts;
create policy "GC users unpin their own posts"
  on public.gc_profile_pinned_posts for delete to authenticated
  using (owner_id = auth.uid());

notify pgrst, 'reload schema';
commit;
