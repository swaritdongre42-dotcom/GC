-- Prevent recursive RLS evaluation when inserting a message reply.
-- The old INSERT policy queried gc_messages directly to validate reply_to_id.
-- That query re-entered gc_messages policies and caused SQLSTATE 42P17.

begin;

create or replace function public.gc_message_reply_matches_conversation(
  target_message uuid,
  target_conversation uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $gc_reply_check$
  select
    public.gc_is_conversation_member(target_conversation)
    and exists (
      select 1
      from public.gc_messages parent
      where parent.id = target_message
        and parent.conversation_id = target_conversation
    );
$gc_reply_check$;

revoke all on function public.gc_message_reply_matches_conversation(uuid, uuid) from public;
grant execute on function public.gc_message_reply_matches_conversation(uuid, uuid) to authenticated;

drop policy if exists "GC friends send messages" on public.gc_messages;
create policy "GC friends send messages"
  on public.gc_messages for insert to authenticated
  with check (
    sender_id = auth.uid()
    and public.gc_is_conversation_member(conversation_id)
    and exists (
      select 1
      from public.gc_conversations c
      where c.id = conversation_id
        and public.gc_are_friends(c.user_low, c.user_high)
        and not public.gc_is_blocked_between(c.user_low, c.user_high)
    )
    and (
      reply_to_id is null
      or public.gc_message_reply_matches_conversation(reply_to_id, conversation_id)
    )
  );

notify pgrst, 'reload schema';
commit;
