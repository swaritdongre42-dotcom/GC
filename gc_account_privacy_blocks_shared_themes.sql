-- GC account privacy, blocks, unfriending and shared chat themes.
-- Apply after gc_profiles.sql, gc_social_messaging.sql and gc_chat_experience.sql.
begin;

alter table public.profiles
  add column if not exists is_private boolean not null default false;

create table if not exists public.gc_user_blocks (
  blocker_id uuid not null references public.profiles(id) on delete cascade,
  blocked_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  constraint gc_user_blocks_not_self check (blocker_id <> blocked_id)
);
alter table public.gc_user_blocks enable row level security;
revoke all on public.gc_user_blocks from anon, authenticated;
grant select on public.gc_user_blocks to authenticated;

drop policy if exists "GC users read their own block list" on public.gc_user_blocks;
create policy "GC users read their own block list"
  on public.gc_user_blocks for select to authenticated
  using (blocker_id = auth.uid());

create or replace function public.gc_is_blocked_between(user_a uuid, user_b uuid)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select (user_a = auth.uid() or user_b = auth.uid()) and exists (
    select 1 from public.gc_user_blocks b
    where (b.blocker_id = user_a and b.blocked_id = user_b)
       or (b.blocker_id = user_b and b.blocked_id = user_a)
  );
$$;

create or replace function public.gc_profile_owner_blocked_viewer(profile_owner uuid, viewer uuid)
returns boolean
language sql stable security definer
set search_path = public
as $gc_profile_block$
  select viewer = auth.uid() and exists (
    select 1 from public.gc_user_blocks b
    where b.blocker_id = profile_owner and b.blocked_id = viewer
  );
$gc_profile_block$;

drop policy if exists "profiles_select_authenticated" on public.profiles;
drop policy if exists "profiles_select_own" on public.profiles;
create policy "profiles_select_authenticated"
  on public.profiles for select to authenticated
  using (
    id = auth.uid()
    or not public.gc_profile_owner_blocked_viewer(id, auth.uid())
  );

create or replace function public.gc_can_view_profile_content(profile_owner uuid)
returns boolean
language sql stable security definer
set search_path = public
as $gc_profile_access$
  select exists (
    select 1 from public.profiles p
    where p.id = profile_owner
      and (
        p.id = auth.uid()
        or (
          not public.gc_is_blocked_between(auth.uid(), profile_owner)
          and (
            not p.is_private
            or public.gc_are_friends(auth.uid(), profile_owner)
          )
        )
      )
  );
$gc_profile_access$;

create or replace function public.gc_set_account_visibility(make_private boolean)
returns boolean
language plpgsql security definer
set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  update public.profiles set is_private = make_private where id = auth.uid();
  if not found then raise exception 'Profile not found'; end if;
  return make_private;
end;
$$;

create or replace function public.gc_friend_count(target_user uuid)
returns integer
language sql stable security definer
set search_path = public
as $gc_friend_count$
  select count(*)::integer
  from public.gc_friend_requests f
  where f.status = 'accepted'
    and (f.sender_id = target_user or f.receiver_id = target_user);
$gc_friend_count$;

create or replace function public.gc_unfriend(target_user uuid)
returns void
language plpgsql security definer
set search_path = public
as $$
declare actor uuid := auth.uid();
begin
  if actor is null then raise exception 'Authentication required'; end if;
  if target_user is null or target_user = actor then raise exception 'Invalid user'; end if;
  delete from public.gc_friend_requests
  where status = 'accepted'
    and ((sender_id = actor and receiver_id = target_user)
      or (sender_id = target_user and receiver_id = actor));
  if not found then raise exception 'Friendship not found'; end if;
end;
$$;

create or replace function public.gc_block_user(target_user uuid)
returns void
language plpgsql security definer
set search_path = public
as $$
declare actor uuid := auth.uid();
begin
  if actor is null then raise exception 'Authentication required'; end if;
  if target_user is null or target_user = actor then raise exception 'Invalid user'; end if;
  if not exists (select 1 from public.profiles where id = target_user) then
    raise exception 'Profile not found';
  end if;
  insert into public.gc_user_blocks(blocker_id, blocked_id)
  values (actor, target_user) on conflict do nothing;
  delete from public.gc_friend_requests
  where (sender_id = actor and receiver_id = target_user)
     or (sender_id = target_user and receiver_id = actor);
end;
$$;

create or replace function public.gc_unblock_user(target_user uuid)
returns void
language plpgsql security definer
set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  delete from public.gc_user_blocks
  where blocker_id = auth.uid() and blocked_id = target_user;
end;
$$;

create or replace function public.gc_send_friend_request(target_user uuid)
returns uuid
language plpgsql security definer
set search_path = public
as $$
declare actor uuid := auth.uid(); request_id uuid;
begin
  if actor is null then raise exception 'Authentication required'; end if;
  if target_user is null or target_user = actor then raise exception 'You cannot send a friend request to yourself'; end if;
  if not exists (select 1 from public.profiles where id = target_user) then raise exception 'Profile not found'; end if;
  if public.gc_is_blocked_between(actor, target_user) then raise exception 'This action is unavailable'; end if;
  if public.gc_are_friends(actor, target_user) then raise exception 'You are already friends'; end if;
  if exists (select 1 from public.gc_friend_requests where status = 'pending' and sender_id = target_user and receiver_id = actor) then
    raise exception 'This person has already sent you a request. Accept it instead.';
  end if;
  insert into public.gc_friend_requests(sender_id, receiver_id, status)
  values (actor, target_user, 'pending') returning id into request_id;
  return request_id;
exception when unique_violation then
  raise exception 'A friend request already exists for this person';
end;
$$;

create or replace function public.gc_get_or_create_direct_conversation(target_user uuid)
returns public.gc_conversations
language plpgsql security definer
set search_path = public
as $$
declare actor uuid := auth.uid(); low_id uuid; high_id uuid; result public.gc_conversations;
begin
  if actor is null then raise exception 'Authentication required'; end if;
  if target_user is null or target_user = actor then raise exception 'Invalid conversation recipient'; end if;
  if public.gc_is_blocked_between(actor, target_user) then raise exception 'Messaging is unavailable'; end if;
  if not public.gc_are_friends(actor, target_user) then raise exception 'You can message only accepted friends'; end if;
  low_id := least(actor, target_user); high_id := greatest(actor, target_user);
  insert into public.gc_conversations(user_low, user_high)
  values (low_id, high_id) on conflict (user_low, user_high) do nothing;
  select * into result from public.gc_conversations where user_low = low_id and user_high = high_id;
  insert into public.gc_conversation_members(conversation_id, user_id)
  values (result.id, actor), (result.id, target_user) on conflict do nothing;
  return result;
end;
$$;

-- A block or unfriend immediately revokes message access, even if the old
-- conversation and its messages remain stored.
drop policy if exists "GC members read messages" on public.gc_messages;
create policy "GC members read messages"
  on public.gc_messages for select to authenticated
  using (
    public.gc_is_conversation_member(conversation_id)
    and exists (
      select 1 from public.gc_conversations c
      where c.id = conversation_id
        and public.gc_are_friends(c.user_low, c.user_high)
        and not public.gc_is_blocked_between(c.user_low, c.user_high)
    )
  );

drop policy if exists "GC friends send messages" on public.gc_messages;
create policy "GC friends send messages"
  on public.gc_messages for insert to authenticated
  with check (
    sender_id = auth.uid()
    and public.gc_is_conversation_member(conversation_id)
    and exists (
      select 1 from public.gc_conversations c
      where c.id = conversation_id
        and public.gc_are_friends(c.user_low, c.user_high)
        and not public.gc_is_blocked_between(c.user_low, c.user_high)
    )
  );

drop policy if exists "GC members read chat media" on storage.objects;
create policy "GC members read chat media"
  on storage.objects for select to authenticated
  using (
    bucket_id = 'gc-chat-media'
    and case
      when (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
      then public.gc_is_conversation_member((storage.foldername(name))[1]::uuid)
        and exists (
          select 1 from public.gc_conversations c
          where c.id = (storage.foldername(name))[1]::uuid
            and public.gc_are_friends(c.user_low, c.user_high)
            and not public.gc_is_blocked_between(c.user_low, c.user_high)
        )
      else false
    end
  );

create table if not exists public.gc_shared_chat_themes (
  conversation_id uuid primary key references public.gc_conversations(id) on delete cascade,
  preset text not null default 'default'
    check (preset in ('default','violet','midnight','rose')),
  background_path text,
  updated_by uuid references public.profiles(id) on delete set null,
  updated_at timestamptz not null default now()
);
alter table public.gc_shared_chat_themes enable row level security;
revoke all on public.gc_shared_chat_themes from anon, authenticated;
grant select, insert, update on public.gc_shared_chat_themes to authenticated;

drop policy if exists "GC members read shared chat themes" on public.gc_shared_chat_themes;
create policy "GC members read shared chat themes"
  on public.gc_shared_chat_themes for select to authenticated
  using (
    public.gc_is_conversation_member(conversation_id)
    and exists (
      select 1 from public.gc_conversations c
      where c.id = conversation_id
        and public.gc_are_friends(c.user_low, c.user_high)
        and not public.gc_is_blocked_between(c.user_low, c.user_high)
    )
  );

drop policy if exists "GC friends update shared chat themes" on public.gc_shared_chat_themes;
create policy "GC friends update shared chat themes"
  on public.gc_shared_chat_themes for all to authenticated
  using (
    public.gc_is_conversation_member(conversation_id)
    and exists (
      select 1 from public.gc_conversations c
      where c.id = conversation_id
        and public.gc_are_friends(c.user_low, c.user_high)
        and not public.gc_is_blocked_between(c.user_low, c.user_high)
    )
  )
  with check (
    public.gc_is_conversation_member(conversation_id)
    and exists (
      select 1 from public.gc_conversations c
      where c.id = conversation_id
        and public.gc_are_friends(c.user_low, c.user_high)
        and not public.gc_is_blocked_between(c.user_low, c.user_high)
    )
  );

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('gc-chat-themes','gc-chat-themes',false,5242880,array['image/jpeg','image/png','image/webp']::text[])
on conflict (id) do update set public=false, file_size_limit=5242880,
  allowed_mime_types=array['image/jpeg','image/png','image/webp']::text[];

drop policy if exists "GC members read shared theme images" on storage.objects;
create policy "GC members read shared theme images"
  on storage.objects for select to authenticated
  using (
    bucket_id='gc-chat-themes'
    and (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    and public.gc_is_conversation_member(((storage.foldername(name))[1])::uuid)
    and exists (
      select 1 from public.gc_conversations c
      where c.id = ((storage.foldername(name))[1])::uuid
        and public.gc_are_friends(c.user_low, c.user_high)
        and not public.gc_is_blocked_between(c.user_low, c.user_high)
    )
  );

drop policy if exists "GC members upload shared theme images" on storage.objects;
create policy "GC members upload shared theme images"
  on storage.objects for insert to authenticated
  with check (
    bucket_id='gc-chat-themes'
    and (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    and public.gc_is_conversation_member(((storage.foldername(name))[1])::uuid)
    and exists (
      select 1 from public.gc_conversations c
      where c.id = ((storage.foldername(name))[1])::uuid
        and public.gc_are_friends(c.user_low, c.user_high)
        and not public.gc_is_blocked_between(c.user_low, c.user_high)
    )
  );

revoke all on function public.gc_is_blocked_between(uuid,uuid) from public;
revoke all on function public.gc_profile_owner_blocked_viewer(uuid,uuid) from public;
revoke all on function public.gc_can_view_profile_content(uuid) from public;
revoke all on function public.gc_set_account_visibility(boolean) from public;
revoke all on function public.gc_friend_count(uuid) from public;
revoke all on function public.gc_unfriend(uuid) from public;
revoke all on function public.gc_block_user(uuid) from public;
revoke all on function public.gc_unblock_user(uuid) from public;
grant execute on function public.gc_is_blocked_between(uuid,uuid) to authenticated;
grant execute on function public.gc_profile_owner_blocked_viewer(uuid,uuid) to authenticated;
grant execute on function public.gc_can_view_profile_content(uuid) to authenticated;
grant execute on function public.gc_set_account_visibility(boolean) to authenticated;
grant execute on function public.gc_friend_count(uuid) to authenticated;
grant execute on function public.gc_unfriend(uuid) to authenticated;
grant execute on function public.gc_block_user(uuid) to authenticated;
grant execute on function public.gc_unblock_user(uuid) to authenticated;

do $$
begin
  execute 'alter publication supabase_realtime add table public.gc_shared_chat_themes';
exception when duplicate_object then null; when undefined_object then null;
end;
$$;

notify pgrst, 'reload schema';
commit;
