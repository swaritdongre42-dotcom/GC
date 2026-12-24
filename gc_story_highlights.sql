-- GC Story archive access and profile Highlights.
-- Apply after gc_stories.sql and gc_account_privacy_blocks_shared_themes.sql.

begin;

create table if not exists public.gc_story_highlights (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id) on delete cascade,
  title text not null check (char_length(trim(title)) between 1 and 24),
  position smallint not null check (position between 0 and 7),
  cover_story_id uuid references public.gc_stories(id) on delete set null,
  created_at timestamptz not null default now(),
  constraint gc_story_highlights_unique_position unique (owner_id, position)
);

create index if not exists gc_story_highlights_owner_order_idx
  on public.gc_story_highlights (owner_id, position);

create table if not exists public.gc_story_highlight_items (
  highlight_id uuid not null references public.gc_story_highlights(id) on delete cascade,
  story_id uuid not null references public.gc_stories(id) on delete cascade,
  position smallint not null check (position between 0 and 19),
  added_at timestamptz not null default now(),
  primary key (highlight_id, story_id),
  constraint gc_story_highlight_items_unique_position unique (highlight_id, position)
);

create index if not exists gc_story_highlight_items_story_idx
  on public.gc_story_highlight_items (story_id);

alter table public.gc_story_highlights enable row level security;
alter table public.gc_story_highlight_items enable row level security;

revoke all on public.gc_story_highlights from anon, authenticated;
revoke all on public.gc_story_highlight_items from anon, authenticated;
grant select, insert, delete on public.gc_story_highlights to authenticated;
grant select, insert, delete on public.gc_story_highlight_items to authenticated;

drop policy if exists "GC viewers read profile highlights" on public.gc_story_highlights;
create policy "GC viewers read profile highlights"
  on public.gc_story_highlights for select to authenticated
  using (public.gc_can_view_profile_content(owner_id));

drop policy if exists "GC users create their own highlights" on public.gc_story_highlights;
create policy "GC users create their own highlights"
  on public.gc_story_highlights for insert to authenticated
  with check (
    owner_id = auth.uid()
    and (
      cover_story_id is null
      or exists (
        select 1 from public.gc_stories s
        where s.id = cover_story_id and s.user_id = auth.uid()
      )
    )
  );

drop policy if exists "GC users delete their own highlights" on public.gc_story_highlights;
create policy "GC users delete their own highlights"
  on public.gc_story_highlights for delete to authenticated
  using (owner_id = auth.uid());

drop policy if exists "GC viewers read visible highlight stories" on public.gc_story_highlight_items;
create policy "GC viewers read visible highlight stories"
  on public.gc_story_highlight_items for select to authenticated
  using (
    exists (
      select 1 from public.gc_story_highlights h
      where h.id = highlight_id
        and public.gc_can_view_profile_content(h.owner_id)
    )
  );

drop policy if exists "GC users add their own highlight stories" on public.gc_story_highlight_items;
create policy "GC users add their own highlight stories"
  on public.gc_story_highlight_items for insert to authenticated
  with check (
    exists (
      select 1
      from public.gc_story_highlights h
      join public.gc_stories s on s.id = story_id
      where h.id = highlight_id
        and h.owner_id = auth.uid()
        and s.user_id = auth.uid()
    )
  );

drop policy if exists "GC users remove stories from their own highlights" on public.gc_story_highlight_items;
create policy "GC users remove stories from their own highlights"
  on public.gc_story_highlight_items for delete to authenticated
  using (
    exists (
      select 1 from public.gc_story_highlights h
      where h.id = highlight_id and h.owner_id = auth.uid()
    )
  );

-- Owners retain private access to their own expired Stories for archive and
-- highlight creation. Other viewers can read a Story after expiry only while
-- it belongs to a visible Highlight.
drop policy if exists "GC viewers read available stories" on public.gc_stories;
create policy "GC viewers read available stories"
  on public.gc_stories for select to authenticated
  using (
    (
      expires_at > now()
      or user_id = auth.uid()
      or exists (
        select 1
        from public.gc_story_highlight_items hi
        join public.gc_story_highlights h on h.id = hi.highlight_id
        where hi.story_id = gc_stories.id
          and public.gc_can_view_profile_content(h.owner_id)
      )
    )
    and (
      user_id = auth.uid()
      or public.gc_can_view_profile_content(user_id)
    )
  );

-- Private Story media remains owner-readable in the archive. Non-owners can
-- read expired media only when a visible Highlight contains its Story.
drop policy if exists "GC viewers read available story media" on storage.objects;
create policy "GC viewers read available story media"
  on storage.objects for select to authenticated
  using (
    bucket_id = 'gc-story-media'
    and exists (
      select 1
      from public.gc_stories s
      where s.media_path = name
        and (
          s.expires_at > now()
          or s.user_id = auth.uid()
          or exists (
            select 1
            from public.gc_story_highlight_items hi
            join public.gc_story_highlights h on h.id = hi.highlight_id
            where hi.story_id = s.id
              and public.gc_can_view_profile_content(h.owner_id)
          )
        )
        and (
          s.user_id = auth.uid()
          or public.gc_can_view_profile_content(s.user_id)
        )
    )
  );

notify pgrst, 'reload schema';
commit;
