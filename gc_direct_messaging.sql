-- Additive migration: open a direct-message thread from an accepted friend's profile.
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
  if actor is null then
    raise exception 'Authentication required';
  end if;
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

  select * into result
  from public.gc_conversations
  where user_low = low_id and user_high = high_id;

  insert into public.gc_conversation_members(conversation_id, user_id)
  values (result.id, actor), (result.id, target_user)
  on conflict (conversation_id, user_id) do nothing;

  return result;
end;
$$;

revoke all on function public.gc_get_or_create_direct_conversation(uuid) from public;
grant execute on function public.gc_get_or_create_direct_conversation(uuid) to authenticated;

commit;
