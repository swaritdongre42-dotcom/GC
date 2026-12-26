-- GC custom profile banners and built-in banner styles
-- Run in Supabase Dashboard → SQL Editor. Safe to run more than once.

alter table public.profiles
  add column if not exists banner_url text,
  add column if not exists banner_style text not null default 'aurora';

alter table public.profiles
  drop constraint if exists profiles_banner_style_check;
alter table public.profiles
  add constraint profiles_banner_style_check
  check (banner_style in ('aurora', 'violet', 'sunset', 'ocean', 'mono'));

alter table public.profiles
  drop constraint if exists profiles_banner_url_length;
alter table public.profiles
  add constraint profiles_banner_url_length
  check (banner_url is null or char_length(banner_url) <= 2048);

-- Existing profile grants are column-scoped; add only the two new fields.
grant insert (banner_url, banner_style) on table public.profiles to authenticated;
grant update (banner_url, banner_style) on table public.profiles to authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'gc-profile-banners',
  'gc-profile-banners',
  true,
  8388608,
  array['image/jpeg', 'image/png', 'image/webp']::text[]
)
on conflict (id) do update set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "GC profile banners are publicly readable" on storage.objects;
create policy "GC profile banners are publicly readable"
  on storage.objects for select to public
  using (bucket_id = 'gc-profile-banners');

drop policy if exists "GC users upload their own profile banners" on storage.objects;
create policy "GC users upload their own profile banners"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'gc-profile-banners'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

drop policy if exists "GC users update their own profile banners" on storage.objects;
create policy "GC users update their own profile banners"
  on storage.objects for update to authenticated
  using (
    bucket_id = 'gc-profile-banners'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  )
  with check (
    bucket_id = 'gc-profile-banners'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );
