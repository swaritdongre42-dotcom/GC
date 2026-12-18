-- GC: enable live inbox updates and allow senders to unsend their own messages.
-- Run once in Supabase SQL Editor.

begin;

grant delete on public.gc_messages to authenticated;

drop policy if exists "GC senders unsend their own messages" on public.gc_messages;
create policy "GC senders unsend their own messages"
  on public.gc_messages for delete to authenticated
  using (
    sender_id = auth.uid()
    and public.gc_is_conversation_member(conversation_id)
    and exists (
      select 1
      from public.gc_conversations c
      where c.id = conversation_id
        and public.gc_are_friends(c.user_low, c.user_high)
        and not public.gc_is_blocked_between(c.user_low, c.user_high)
    )
  );

drop policy if exists "GC users remove their own chat media" on storage.objects;
create policy "GC users remove their own chat media"
  on storage.objects for delete to authenticated
  using (
    bucket_id = 'gc-chat-media'
    and (storage.foldername(name))[2] = auth.uid()::text
    and public.gc_is_conversation_member(((storage.foldername(name))[1])::uuid)
  );

do $
begin
  alter publication supabase_realtime add table public.gc_messages;
exception
  when duplicate_object then null;
  when undefined_object then null;
end;
$$;

notify pgrst, 'reload schema';
commit;
