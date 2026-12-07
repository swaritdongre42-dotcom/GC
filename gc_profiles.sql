-- =============================================================================
-- GC  ·  public.profiles  ·  Supabase SQL setup
-- Run in: Supabase Dashboard → SQL Editor → New query → paste → Run.
-- Safe to run more than once.
--
-- BEFORE YOU RUN IT (only if this Supabase project was used for earlier GC
-- experiments): a pre-existing public.profiles table keeps its old columns,
-- because "create table if not exists" does not change an existing table, and
-- old policies are NOT removed (Postgres ORs policies together, so a leftover
-- permissive policy would defeat the security below). Run these three read-only
-- queries first, one at a time, and look at the results:
--
--   select column_name, data_type, is_nullable
--   from information_schema.columns
--   where table_schema = 'public' and table_name = 'profiles' order by ordinal_position;
--
--   select policyname, cmd, roles, qual, with_check
--   from pg_policies where schemaname = 'public' and tablename = 'profiles';
--
--   select tgname, tgrelid::regclass as on_table
--   from pg_trigger
--   where not tgisinternal and tgrelid in ('auth.users'::regclass, 'public.profiles'::regclass);
--
-- If there is no profiles table, or its columns already match the ones below,
-- continue. If it holds only disposable test data you can start clean with:
--   drop table public.profiles cascade;
-- GC creates profiles from the app (after sign-in), so a trigger on auth.users
-- that also inserts profile rows would conflict with the app: remove it.
-- =============================================================================


-- 1. Table ---------------------------------------------------------------------
create table if not exists public.profiles (
  id          uuid primary key references auth.users (id) on delete cascade,
  username    text not null,
  full_name   text not null,
  bio         text not null default '',
  avatar_url  text,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),

  -- Usernames are stored lower-case, so a plain UNIQUE also makes them
  -- case-insensitively unique ("Riya" and "riya" cannot both exist).
  constraint profiles_username_key     unique (username),
  constraint profiles_username_format  check (username ~ '^[a-z0-9_.]{3,24}$'),
  constraint profiles_full_name_length check (char_length(btrim(full_name)) between 1 and 40),
  constraint profiles_bio_length       check (char_length(bio) <= 120),
  constraint profiles_avatar_url_length check (avatar_url is null or char_length(avatar_url) <= 2048)
);


-- 2. Keep updated_at honest ------------------------------------------------------
create or replace function public.gc_set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists gc_profiles_set_updated_at on public.profiles;
create trigger gc_profiles_set_updated_at
  before update on public.profiles
  for each row execute function public.gc_set_updated_at();


-- 3. Row Level Security -----------------------------------------------------------
alter table public.profiles enable row level security;

drop policy if exists "profiles_select_own" on public.profiles;
create policy "profiles_select_own"
  on public.profiles for select to authenticated
  using ((select auth.uid()) = id);

drop policy if exists "profiles_insert_own" on public.profiles;
create policy "profiles_insert_own"
  on public.profiles for insert to authenticated
  with check ((select auth.uid()) = id);

drop policy if exists "profiles_update_own" on public.profiles;
create policy "profiles_update_own"
  on public.profiles for update to authenticated
  using      ((select auth.uid()) = id)
  with check ((select auth.uid()) = id);

-- There is deliberately no DELETE policy and no DELETE grant: a profile is only
-- removed when its auth.users row is deleted (ON DELETE CASCADE).


-- 4. Grants (least privilege) -----------------------------------------------------
-- Supabase grants new tables to anon/authenticated by default; reset that first.
revoke all on table public.profiles from anon, authenticated;

grant select on table public.profiles to authenticated;
grant insert (id, username, full_name, bio, avatar_url) on table public.profiles to authenticated;
-- id and created_at can never be changed by the app; updated_at is trigger-managed.
grant update (username, full_name, bio, avatar_url) on table public.profiles to authenticated;


-- 5. Verify (read-only) -----------------------------------------------------------
-- Expect: row security = true, exactly 3 policies (select / insert / update), and
-- no policy for the anon role. Any additional policy listed here is a leftover
-- you should review.
select c.relrowsecurity as row_security_enabled
from pg_class c
where c.oid = 'public.profiles'::regclass;

select policyname, cmd, roles, qual, with_check
from pg_policies
where schemaname = 'public' and tablename = 'profiles'
order by policyname;
