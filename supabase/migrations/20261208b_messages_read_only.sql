-- Chat messages: the person who receives a message can only mark it read, never edit it.
create or replace function public.messages_only_read_changes()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if current_user in ('anon','authenticated') and (
     new.body is distinct from old.body or new.sender_id is distinct from old.sender_id
     or new.recipient_id is distinct from old.recipient_id or new.listing_id is distinct from old.listing_id
     or new.created_at is distinct from old.created_at or new.id is distinct from old.id) then
    raise exception 'Messages cannot be edited';
  end if;
  return new;
end $$;
create trigger messages_only_read_changes before update on public.messages
  for each row execute function public.messages_only_read_changes();
