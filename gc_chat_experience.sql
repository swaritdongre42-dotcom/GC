-- GC chat experience and direct-message repair.
-- Run once in Supabase SQL Editor after gc_social_messaging.sql.

begin;

create or replace function public.gc_get_or_create_direct_conversation(target_user uuid)
returns public.gc_conversations
language plpgsql
security definer
set search_path = public
as $$
declare
  actor uuid := auth.uid();
  low_id uuid;
  high_id uuid;
  result public.gc_conversations;
begin
  if actor is null then raise exception 'Authentication required'; end if;
  if target_user is null or target_user = actor then
    raise exception 'Invalid conversation recipient';
  end if;
  if not public.gc_are_friends(actor, target_user) then
    raise exception 'You can message only accepted friends';
  end if;

  low_id := least(actor, target_user);
  high_id := greatest(actor, target_user);

  insert into public.gc_conversations(user_low, user_high)
  values (low_id, high_id)
  on conflict (user_low, user_high) do nothing;

  select * into result from public.gc_conversations
  where user_low = low_id and user_high = high_id;

  insert into public.gc_conversation_members(conversation_id, user_id)
  values (result.id, actor), (result.id, target_user)
  on conflict (conversation_id, user_id) do nothing;

  return result;
end;
$$;

revoke all on function public.gc_get_or_create_direct_conversation(uuid) from public;
grant execute on function public.gc_get_or_create_direct_conversation(uuid) to authenticated;

create table if not exists public.gc_conversation_preferences (
  conversation_id uuid not null references public.gc_conversations(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  nickname text,
  theme text not null default 'default'
    check (theme in ('default', 'violet', 'midnight', 'rose')),
  updated_at timestamptz not null default now(),
  primary key (conversation_id, user_id)
);

alter table public.gc_conversation_preferences enable row level security;
grant select, insert, update on public.gc_conversation_preferences to authenticated;

drop policy if exists "GC users read own conversation preferences" on public.gc_conversation_preferences;
create policy "GC users read own conversation preferences"
  on public.gc_conversation_preferences for select to authenticated
  using (user_id = auth.uid() and public.gc_is_conversation_member(conversation_id));

drop policy if exists "GC users insert own conversation preferences" on public.gc_conversation_preferences;
create policy "GC users insert own conversation preferences"
  on public.gc_conversation_preferences for insert to authenticated
  with check (user_id = auth.uid() and public.gc_is_conversation_member(conversation_id));

drop policy if exists "GC users update own conversation preferences" on public.gc_conversation_preferences;
create policy "GC users update own conversation preferences"
  on public.gc_conversation_preferences for update to authenticated
  using (user_id = auth.uid() and public.gc_is_conversation_member(conversation_id))
  with check (user_id = auth.uid() and public.gc_is_conversation_member(conversation_id));

notify pgrst, 'reload schema';
commit;
