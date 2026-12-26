-- GC direct-message replies, reactions and pinned messages.
-- Apply after gc_social_messaging.sql, gc_account_privacy_blocks_shared_themes.sql,
-- gc_chat_experience.sql and gc_message_unsend_realtime.sql.

begin;

alter table public.gc_messages
  add column if not exists reply_to_id uuid
    references public.gc_messages(id) on delete set null,
  add column if not exists reaction_revision integer not null default 0,
  add column if not exists pin_revision integer not null default 0;

create index if not exists gc_messages_reply_to_idx
  on public.gc_messages (reply_to_id)
  where reply_to_id is not null;

-- Each participant can have one reaction per message and change it later.
create table if not exists public.gc_message_reactions (
  conversation_id uuid not null references public.gc_conversations(id) on delete cascade,
  message_id uuid not null references public.gc_messages(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  reaction text not null check (reaction in ('❤️', '😂', '😮', '😢', '👍', '🙏', '🔥')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (message_id, user_id)
);

create index if not exists gc_message_reactions_conversation_idx
  on public.gc_message_reactions (conversation_id, message_id);

alter table public.gc_message_reactions enable row level security;
revoke all on public.gc_message_reactions from anon, authenticated;
grant select, insert, update, delete on public.gc_message_reactions to authenticated;

drop policy if exists "GC members read message reactions" on public.gc_message_reactions;
create policy "GC members read message reactions"
  on public.gc_message_reactions for select to authenticated
  using (public.gc_is_conversation_member(conversation_id));

drop policy if exists "GC members add their own message reactions" on public.gc_message_reactions;
create policy "GC members add their own message reactions"
  on public.gc_message_reactions for insert to authenticated
  with check (
    user_id = auth.uid()
    and public.gc_is_conversation_member(conversation_id)
    and exists (
      select 1 from public.gc_messages m
      where m.id = gc_message_reactions.message_id
        and m.conversation_id = gc_message_reactions.conversation_id
    )
    and exists (
      select 1 from public.gc_conversations c
      where c.id = conversation_id
        and public.gc_are_friends(c.user_low, c.user_high)
        and not public.gc_is_blocked_between(c.user_low, c.user_high)
    )
  );

drop policy if exists "GC users update their own message reactions" on public.gc_message_reactions;
create policy "GC users update their own message reactions"
  on public.gc_message_reactions for update to authenticated
  using (user_id = auth.uid() and public.gc_is_conversation_member(conversation_id))
  with check (
    user_id = auth.uid()
    and public.gc_is_conversation_member(conversation_id)
    and exists (
      select 1 from public.gc_messages m
      where m.id = gc_message_reactions.message_id
        and m.conversation_id = gc_message_reactions.conversation_id
    )
    and exists (
      select 1 from public.gc_conversations c
      where c.id = conversation_id
        and public.gc_are_friends(c.user_low, c.user_high)
        and not public.gc_is_blocked_between(c.user_low, c.user_high)
    )
  );

drop policy if exists "GC users remove their own message reactions" on public.gc_message_reactions;
create policy "GC users remove their own message reactions"
  on public.gc_message_reactions for delete to authenticated
  using (user_id = auth.uid() and public.gc_is_conversation_member(conversation_id));

-- Both conversation members may pin or unpin messages in their shared chat.
create table if not exists public.gc_pinned_messages (
  conversation_id uuid not null references public.gc_conversations(id) on delete cascade,
  message_id uuid not null references public.gc_messages(id) on delete cascade,
  pinned_by uuid not null references public.profiles(id) on delete cascade,
  pinned_at timestamptz not null default now(),
  primary key (conversation_id, message_id)
);

create index if not exists gc_pinned_messages_conversation_idx
  on public.gc_pinned_messages (conversation_id, pinned_at desc);

alter table public.gc_pinned_messages enable row level security;
revoke all on public.gc_pinned_messages from anon, authenticated;
grant select, insert, delete on public.gc_pinned_messages to authenticated;

drop policy if exists "GC members read pinned messages" on public.gc_pinned_messages;
create policy "GC members read pinned messages"
  on public.gc_pinned_messages for select to authenticated
  using (public.gc_is_conversation_member(conversation_id));

drop policy if exists "GC members pin messages" on public.gc_pinned_messages;
create policy "GC members pin messages"
  on public.gc_pinned_messages for insert to authenticated
  with check (
    pinned_by = auth.uid()
    and public.gc_is_conversation_member(conversation_id)
    and exists (
      select 1 from public.gc_messages m
      where m.id = gc_pinned_messages.message_id
        and m.conversation_id = gc_pinned_messages.conversation_id
    )
    and exists (
      select 1 from public.gc_conversations c
      where c.id = conversation_id
        and public.gc_are_friends(c.user_low, c.user_high)
        and not public.gc_is_blocked_between(c.user_low, c.user_high)
    )
  );

drop policy if exists "GC members unpin messages" on public.gc_pinned_messages;
create policy "GC members unpin messages"
  on public.gc_pinned_messages for delete to authenticated
  using (public.gc_is_conversation_member(conversation_id));

-- Check reply targets are inside the same conversation. The insert policy
-- still enforces sender identity, membership and the accepted-friend rule.
drop policy if exists "GC friends send messages" on public.gc_messages;
create policy "GC friends send messages"
  on public.gc_messages for insert to authenticated
  with check (
    sender_id = auth.uid()
    and public.gc_is_conversation_member(conversation_id)
    and exists (
      select 1
      from public.gc_conversations c
      where c.id = conversation_id
        and public.gc_are_friends(c.user_low, c.user_high)
        and not public.gc_is_blocked_between(c.user_low, c.user_high)
    )
    and (
      reply_to_id is null
      or exists (
        select 1 from public.gc_messages parent
        where parent.id = gc_messages.reply_to_id
          and parent.conversation_id = gc_messages.conversation_id
      )
    )
  );

create or replace function public.gc_bump_message_reaction_revision()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  target_message uuid;
begin
  target_message := coalesce(new.message_id, old.message_id);
  update public.gc_messages
    set reaction_revision = reaction_revision + 1
    where id = target_message;
  return null;
end;
$$;

drop trigger if exists gc_message_reaction_revision on public.gc_message_reactions;
create trigger gc_message_reaction_revision
  after insert or update or delete on public.gc_message_reactions
  for each row execute function public.gc_bump_message_reaction_revision();

create or replace function public.gc_bump_message_pin_revision()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  target_message uuid;
begin
  target_message := coalesce(new.message_id, old.message_id);
  update public.gc_messages
    set pin_revision = pin_revision + 1
    where id = target_message;
  return null;
end;
$$;

drop trigger if exists gc_message_pin_revision on public.gc_pinned_messages;
create trigger gc_message_pin_revision
  after insert or delete on public.gc_pinned_messages
  for each row execute function public.gc_bump_message_pin_revision();

do $gc_realtime$
begin
  begin
    alter publication supabase_realtime add table public.gc_message_reactions;
  exception when duplicate_object then null;
  end;
  begin
    alter publication supabase_realtime add table public.gc_pinned_messages;
  exception when duplicate_object then null;
  end;
exception when undefined_object then null;
end;
$gc_realtime$;

notify pgrst, 'reload schema';
commit;
