-- GC public profile discovery migration
-- Run only after reviewing the current profiles table and RLS policies.
-- This makes the existing public profile columns readable to authenticated
-- GC users so search and profile viewing can work.
--
-- The profiles table contains profile fields only (username, display name,
-- bio, avatar URL and timestamps). It does not contain email or auth secrets.
-- Do not add private account data to this table.

begin;

drop policy if exists "profiles_select_own" on public.profiles;
drop policy if exists "profiles_select_authenticated" on public.profiles;

create policy "profiles_select_authenticated"
  on public.profiles
  for select
  to authenticated
  using (true);

-- Keep select permission limited to signed-in users.
revoke select on table public.profiles from anon;
grant select on table public.profiles to authenticated;

commit;

-- Verify: expect one SELECT policy for authenticated with qual = true.
select policyname, cmd, roles, qual
from pg_policies
where schemaname = 'public'
  and tablename = 'profiles'
  and cmd = 'SELECT'
order by policyname;
