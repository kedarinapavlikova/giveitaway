-- GiveItAway security round two, part B (Dec 29, 2026).
-- Run ONLY AFTER the matching app update is live on giveitawayapp.com:
-- older pages ask for every profile column (sign-in would break) and the older email code expects the old password.
-- No data is deleted. Safe to run twice.

begin;

-- 1. Notification emails: replace the guessable password with a random 256-bit one kept in the vault.
--    api/send-notification.js checks it against a SHA-256 fingerprint, so nobody ever copies the real value around.
do $$
begin
  if not exists (select 1 from vault.secrets where name = 'gia_notify_token') then
    perform vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'gia_notify_token',
      'Sent by notify_on_new_message() to /api/send-notification');
  end if;
end $$;

create or replace function public.notify_on_new_message()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare
  recipient_email text;
  recipient_name  text;
  sender_name     text;
  item_title      text;
  notif_type      text;
  token           text;
begin
  -- One email per conversation burst: skip if this sender already messaged this person in the last 5 minutes
  if exists (
    select 1 from messages
    where sender_id = new.sender_id and recipient_id = new.recipient_id
      and id <> new.id and created_at > now() - interval '5 minutes'
  ) then
    return new;
  end if;

  select p.name, u.email into recipient_name, recipient_email
  from profiles p join auth.users u on u.id = p.id
  where p.id = new.recipient_id;

  select name into sender_name from profiles where id = new.sender_id;
  select title into item_title from listings where id = new.listing_id;

  if exists (select 1 from listings where id = new.listing_id and user_id = new.recipient_id)
     and (select count(*) from messages where listing_id = new.listing_id and sender_id = new.sender_id) = 1 then
    notif_type := 'claim';
  else
    notif_type := 'message';
  end if;

  select decrypted_secret into token from vault.decrypted_secrets where name = 'gia_notify_token';

  perform net.http_post(
    url := 'https://www.giveitawayapp.com/api/send-notification',
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-gia-token', coalesce(token, '')),
    body := jsonb_build_object(
      'type',           notif_type,
      'recipientEmail', recipient_email,
      'recipientName',  coalesce(recipient_name, 'neighbour'),
      'senderName',     coalesce(sender_name, 'Someone'),
      'itemTitle',      coalesce(item_title, 'an item')
    )
  );
  return new;
end $$;
revoke execute on function public.notify_on_new_message() from public, anon, authenticated;

-- The fingerprint is safe to show: a random 256-bit value can't be worked back out of its hash.
create or replace function public.gia_notify_fingerprint()
returns text language sql stable security definer set search_path = '' as $$
  select encode(extensions.digest(decrypted_secret, 'sha256'), 'hex')
  from vault.decrypted_secrets where name = 'gia_notify_token';
$$;
revoke execute on function public.gia_notify_fingerprint() from public;
grant execute on function public.gia_notify_fingerprint() to anon, authenticated;

-- 2. Hide supporters' Stripe ids from the public API.
revoke select on public.profiles from anon, authenticated;
grant select (id, name, neighbourhood, city, bio, supporter_tier, items_given, karma_points, created_at)
  on public.profiles to anon, authenticated;

commit;
