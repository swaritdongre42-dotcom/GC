-- Allow Story viewers to load separately stored image layers.
-- Apply this migration once in the Supabase SQL Editor.
begin;

drop policy if exists "GC viewers read available story media" on storage.objects;
create policy "GC viewers read available story media"
  on storage.objects for select to authenticated
  using (
    bucket_id = 'gc-story-media'
    and exists (
      select 1
      from public.gc_stories s
      where s.expires_at > now()
        and public.gc_can_view_profile_content(s.user_id)
        and (
          s.media_path = name
          or exists (
            select 1
            from jsonb_array_elements(coalesce(s.overlays, '[]'::jsonb)) as layer(value)
            where layer.value ->> 'type' = 'image'
              and layer.value ->> 'mediaPath' = name
          )
        )
    )
  );

commit;
