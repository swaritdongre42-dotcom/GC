-- GC social and messaging foundation
-- Run once in Supabase Dashboard -> SQL Editor.
-- Friend requests are the only way to establish a connection. Direct messages
-- and private media are restricted to accepted friends / conversation members.

begin;

create extension if not exists pgcrypto;

create table if not exists public.gc_friend_requests (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid not null references public.profiles(id) on delete cascade,
  receiver_id uuid not null references public.profiles(id) on delete cascade,
  status text not null default 'pending'
    check (status in ('pending', 'accepted', 'declined', 'cancelled')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint gc_friend_requests_not_self check (sender_id <> receiver_id)
  -- Historical requests may be repeated after decline or cancellation.
);

-- Only one active request or friendship can exist for a pair, regardless of direction.
create unique index if not exists gc_friend_requests_one_active_pair
  on public.gc_friend_requests (
    least(sender_id, receiver_id),
    greatest(sender_id, receiver_id)
  )
  where status in ('pending', 'accepted');

create index if not exists gc_friend_requests_receiver_pending
  on public.gc_friend_requests(receiver_id, created_at desc)
  where status = 'pending';

create table if not exists public.gc_conversations (
  id uuid primary key default gen_random_uuid(),
  conversation_type text not null default 'direct'
    check (conversation_type = 'direct'),
  user_low uuid not null references public.profiles(id) on delete cascade,
  user_high uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  constraint gc_conversations_distinct_users check (user_low < user_high),
  constraint gc_conversations_pair_unique unique (user_low, user_high)
);

create table if not exists public.gc_conversation_members (
  conversation_id uuid not null references public.gc_conversations(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  joined_at timestamptz not null default now(),
  primary key (conversation_id, user_id)
);

create index if not exists gc_conversation_members_user
  on public.gc_conversation_members(user_id, conversation_id);

create table if not exists public.gc_messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.gc_conversations(id) on delete cascade,
  sender_id uuid not null references public.profiles(id) on delete cascade,
  message_type text not null default 'text'
    check (message_type in ('text', 'image', 'video', 'gif')),
  body text,
  media_path text,
  media_mime_type text,
  media_size_bytes bigint,
  created_at timestamptz not null default now(),
  constraint gc_messages_content_present check (
    (message_type = 'text' and length(trim(coalesce(body, ''))) between 1 and 4000
      and media_path is null)
    or
    (message_type <> 'text' and media_path is not null
      and body is null)
  ),
  constraint gc_messages_media_size check (
    media_size_bytes is null or media_size_bytes between 1 and 26214400
  )
);

create index if not exists gc_messages_conversation_created
  on public.gc_messages(conversation_id, created_at desc);

create or replace function public.gc_is_conversation_member(target_conversation uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.gc_conversation_members m
    where m.conversation_id = target_conversation
      and m.user_id = auth.uid()
  );
$$;

create or replace function public.gc_are_friends(user_a uuid, user_b uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select
    (user_a = auth.uid() or user_b = auth.uid())
    and exists (
      select 1
      from public.gc_friend_requests f
      where f.status = 'accepted'
        and ((f.sender_id = user_a and f.receiver_id = user_b)
          or (f.sender_id = user_b and f.receiver_id = user_a))
    );
$$;

alter table public.gc_friend_requests enable row level security;
alter table public.gc_conversations enable row level security;
alter table public.gc_conversation_members enable row level security;
alter table public.gc_messages enable row level security;

drop policy if exists "GC participants read friend requests" on public.gc_friend_requests;
create policy "GC participants read friend requests"
  on public.gc_friend_requests for select to authenticated
  using (sender_id = auth.uid() or receiver_id = auth.uid());

-- Writes are performed only through the validated RPC functions below.
drop policy if exists "GC members read their conversations" on public.gc_conversations;
create policy "GC members read their conversations"
  on public.gc_conversations for select to authenticated
  using (public.gc_is_conversation_member(id));

drop policy if exists "GC members read conversation members" on public.gc_conversation_members;
create policy "GC members read conversation members"
  on public.gc_conversation_members for select to authenticated
  using (public.gc_is_conversation_member(conversation_id));

drop policy if exists "GC members read messages" on public.gc_messages;
create policy "GC members read messages"
  on public.gc_messages for select to authenticated
  using (public.gc_is_conversation_member(conversation_id));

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
    )
  );

create or replace function public.gc_send_friend_request(target_user uuid)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  actor uuid := auth.uid();
  request_id uuid;
begin
  if actor is null then raise exception 'Authentication required'; end if;
  if target_user is null or target_user = actor then
    raise exception 'You cannot send a friend request to yourself';
  end if;
  if not exists (select 1 from public.profiles where id = target_user) then
    raise exception 'Profile not found';
  end if;

  if public.gc_are_friends(actor, target_user) then
    raise exception 'You are already friends';
  end if;

  if exists (
    select 1 from public.gc_friend_requests
    where status = 'pending'
      and sender_id = target_user and receiver_id = actor
  ) then
    raise exception 'This person has already sent you a request. Accept it instead.';
  end if;

  insert into public.gc_friend_requests(sender_id, receiver_id, status)
  values (actor, target_user, 'pending')
  returning id into request_id;

  return request_id;
exception
  when unique_violation then
    raise exception 'A friend request already exists for this person';
end;
$$;

create or replace function public.gc_respond_friend_request(
  request_id uuid,
  accept_request boolean
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  actor uuid := auth.uid();
  sender uuid;
  receiver uuid;
  convo uuid;
  low_user uuid;
  high_user uuid;
begin
  if actor is null then raise exception 'Authentication required'; end if;

  update public.gc_friend_requests
    set status = case when accept_request then 'accepted' else 'declined' end,
        updated_at = now()
    where id = request_id
      and receiver_id = actor
      and status = 'pending'
    returning sender_id, receiver_id into sender, receiver;

  if sender is null then raise exception 'Pending friend request not found'; end if;

  if accept_request then
    low_user := least(sender, receiver);
    high_user := greatest(sender, receiver);

    insert into public.gc_conversations(user_low, user_high)
      values (low_user, high_user)
      on conflict (user_low, user_high) do update set user_low = excluded.user_low
      returning id into convo;

    insert into public.gc_conversation_members(conversation_id, user_id)
      values (convo, low_user), (convo, high_user)
      on conflict do nothing;
  end if;

  return request_id;
end;
$$;

create or replace function public.gc_cancel_friend_request(request_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.gc_friend_requests
    set status = 'cancelled', updated_at = now()
    where id = request_id
      and sender_id = auth.uid()
      and status = 'pending';
  if not found then raise exception 'Pending friend request not found'; end if;
end;
$$;

revoke all on function public.gc_is_conversation_member(uuid) from public;
revoke all on function public.gc_are_friends(uuid, uuid) from public;
revoke all on function public.gc_send_friend_request(uuid) from public;
revoke all on function public.gc_respond_friend_request(uuid, boolean) from public;
revoke all on function public.gc_cancel_friend_request(uuid) from public;

grant execute on function public.gc_is_conversation_member(uuid) to authenticated;
grant execute on function public.gc_are_friends(uuid, uuid) to authenticated;
grant execute on function public.gc_send_friend_request(uuid) to authenticated;
grant execute on function public.gc_respond_friend_request(uuid, boolean) to authenticated;
grant execute on function public.gc_cancel_friend_request(uuid) to authenticated;

-- Private bucket: files are addressed by conversation/user/file path.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'gc-chat-media',
  'gc-chat-media',
  false,
  26214400,
  array['image/jpeg', 'image/png', 'image/webp', 'image/gif', 'video/mp4', 'video/webm', 'video/quicktime']::text[]
)
on conflict (id) do update set
  public = false,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "GC conversation members read chat media" on storage.objects;
create policy "GC conversation members read chat media"
  on storage.objects for select to authenticated
  using (
    bucket_id = 'gc-chat-media'
    and case
      when (storage.foldername(name))[1] ~*
        '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}
  );

drop policy if exists "GC conversation members upload chat media" on storage.objects;
create policy "GC conversation members upload chat media"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'gc-chat-media'
    and (storage.foldername(name))[2] = auth.uid()::text
    and public.gc_is_conversation_member((storage.foldername(name))[1]::uuid)
    and exists (
      select 1 from public.gc_conversations c
      where c.id = (storage.foldername(name))[1]::uuid
        and public.gc_are_friends(c.user_low, c.user_high)
    )
  );

commit;

-- Enable Realtime for messages (safe to run if already included).
do $$
begin
  execute 'alter publication supabase_realtime add table public.gc_messages';
exception
  when duplicate_object then null;
  when undefined_object then null;
end;
$$;

      then public.gc_is_conversation_member((storage.foldername(name))[1]::uuid)
      else false
    end
  );

drop policy if exists "GC conversation members upload chat media" on storage.objects;
create policy "GC conversation members upload chat media"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'gc-chat-media'
    and (storage.foldername(name))[2] = auth.uid()::text
    and case
      when (storage.foldername(name))[1] ~*
        '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}
    and exists (
      select 1 from public.gc_conversations c
      where c.id = (storage.foldername(name))[1]::uuid
        and public.gc_are_friends(c.user_low, c.user_high)
    )
  );

commit;

-- Enable Realtime for messages (safe to run if already included).
do $$
begin
  execute 'alter publication supabase_realtime add table public.gc_messages';
exception
  when duplicate_object then null;
  when undefined_object then null;
end;
$$;

      then public.gc_is_conversation_member((storage.foldername(name))[1]::uuid)
      else false
    end
    and exists (
      select 1 from public.gc_conversations c
      where c.id = (storage.foldername(name))[1]::uuid
        and public.gc_are_friends(c.user_low, c.user_high)
    )
  );

commit;

-- Enable Realtime for messages (safe to run if already included).
do $$
begin
  execute 'alter publication supabase_realtime add table public.gc_messages';
exception
  when duplicate_object then null;
  when undefined_object then null;
end;
$$;
