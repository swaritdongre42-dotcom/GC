-- GC profile friend list RPC.
-- Returns accepted friends of a profile while hiding accounts blocked
-- between the viewer and each listed friend.
begin;

create or replace function public.gc_list_profile_friends(target_user uuid)
returns setof public.profiles
language sql
stable
security definer
set search_path = public
as $gc_profile_friends$
  select p.*
  from public.gc_friend_requests f
  join public.profiles p
    on p.id = case
      when f.sender_id = target_user then f.receiver_id
      else f.sender_id
    end
  where f.status = 'accepted'
    and (f.sender_id = target_user or f.receiver_id = target_user)
    and target_user <> auth.uid()
      or (
        f.status = 'accepted'
        and (f.sender_id = target_user or f.receiver_id = target_user)
        and target_user = auth.uid()
      )
    and not public.gc_is_blocked_between(auth.uid(), p.id)
  order by lower(p.username);
$gc_profile_friends$;

revoke all on function public.gc_list_profile_friends(uuid) from public;
grant execute on function public.gc_list_profile_friends(uuid) to authenticated;

notify pgrst, 'reload schema';
commit;
