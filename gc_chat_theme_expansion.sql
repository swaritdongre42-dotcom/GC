-- Expand the shared GC chat theme presets.
-- Run this once in the Supabase SQL Editor after the existing shared-themes migration.

begin;

alter table public.gc_shared_chat_themes
  drop constraint if exists gc_shared_chat_themes_preset_check;

alter table public.gc_shared_chat_themes
  add constraint gc_shared_chat_themes_preset_check
  check (preset in (
    'default',
    'violet',
    'midnight',
    'rose',
    'ocean',
    'emerald',
    'sunset',
    'mono',
    'cyber'
  ));

commit;
