-- GiveItAway security round two (Dec 29, 2026).
-- Works with the app before and after the matching app update. No data is deleted. Safe to run twice.

begin;

-- 1. The database, not the browser, decides timestamps, ownership and starting status.
--    (Backdated rows used to slip past the anti-spam limits; future-dated ones could pin a post to the top.)
--    Named a_* so it runs before the *_rate_limit triggers.
create or replace function public.gia_guard_row()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if current_user not in ('anon', 'authenticated') then return new; end if;

  if tg_op = 'INSERT' then
    new.created_at := now();
  else
    new.created_at := old.created_at;
  end if;

  if tg_table_name = 'messages' and tg_op = 'INSERT' then
    new.read := false;
  elsif tg_table_name = 'reports' then
    new.status := 'pending';
  elsif tg_table_name = 'listings' then
    if tg_op = 'INSERT' then
      new.status := 'available';
    else
      new.id := old.id;
      new.user_id := old.user_id;
      new.post_type := old.post_type;
    end if;
    if new.photo_url is not null
       and (tg_op = 'INSERT' or new.photo_url is distinct from old.photo_url)
       and not starts_with(new.photo_url,
         'https://rpqyszpzyivypbfykakg.supabase.co/storage/v1/object/public/listing-photos/' || new.user_id || '/') then
      raise exception 'Photos must be uploaded through the app';
    end if;
    if octet_length(coalesce(new.sizes::text, '')) > 2000
       or octet_length(coalesce(new.pickup_options::text, '')) > 500
       or char_length(coalesce(new.neighbourhood, '')) > 120
       or char_length(coalesce(new.category, '')) > 40
       or char_length(coalesce(new.condition, '')) > 40 then
      raise exception 'That listing has too much text in it';
    end if;
  elsif tg_table_name = 'feedback' then
    if octet_length(coalesce(new.tags::text, '')) > 1000 or char_length(coalesce(new.rating, '')) > 40 then
      raise exception 'That feedback has too much text in it';
    end if;
  end if;
  return new;
end $$;
revoke execute on function public.gia_guard_row() from public, anon, authenticated;

drop trigger if exists a_guard_row on public.listings;
drop trigger if exists a_guard_row on public.messages;
drop trigger if exists a_guard_row on public.reports;
drop trigger if exists a_guard_row on public.feedback;
create trigger a_guard_row before insert or update on public.listings for each row execute function public.gia_guard_row();
create trigger a_guard_row before insert on public.messages for each row execute function public.gia_guard_row();
create trigger a_guard_row before insert on public.reports  for each row execute function public.gia_guard_row();
create trigger a_guard_row before insert on public.feedback for each row execute function public.gia_guard_row();

-- 2. Giving Levels: only really marking an item as given moves the count. Nobody can type in their own score.
create or replace function public.protect_supporter_fields()
returns trigger language plpgsql set search_path = '' as $$
begin
  if current_user in ('anon', 'authenticated') then
    if tg_op = 'INSERT' then
      new.supporter_tier := null;
      new.stripe_customer_id := null;
      new.stripe_subscription_id := null;
      new.items_given := 0;
      new.karma_points := 0;
      new.created_at := now();
    else
      new.supporter_tier := old.supporter_tier;
      new.stripe_customer_id := old.stripe_customer_id;
      new.stripe_subscription_id := old.stripe_subscription_id;
      new.items_given := old.items_given;
      new.karma_points := old.karma_points;
      new.created_at := old.created_at;
    end if;
    if char_length(coalesce(new.neighbourhood, '')) > 120 or char_length(coalesce(new.city, '')) > 80 then
      raise exception 'That profile has too much text in it';
    end if;
  end if;
  return new;
end $$;

create or replace function public.gia_count_given()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if coalesce(new.post_type, 'giving') = 'iso' then return null; end if;
  if new.status = 'given' and old.status is distinct from 'given' then
    update public.profiles set items_given = coalesce(items_given, 0) + 1 where id = new.user_id;
  elsif old.status = 'given' and new.status is distinct from 'given' then
    update public.profiles set items_given = greatest(coalesce(items_given, 0) - 1, 0) where id = new.user_id;
  end if;
  return null;
end $$;
revoke execute on function public.gia_count_given() from public, anon, authenticated;
drop trigger if exists listings_count_given on public.listings;
create trigger listings_count_given after update of status on public.listings
  for each row execute function public.gia_count_given();

-- 3. Messages: you can start a chat only with someone whose listing it is, or reply to someone who wrote to you.
--    (Before, any account could message every member directly.)
drop policy if exists "Users can insert their own messages" on public.messages;
drop policy if exists "Message listing owners or reply" on public.messages;
create policy "Message listing owners or reply" on public.messages
  for insert to authenticated
  with check (
    (select auth.uid()) = sender_id
    and (
      exists (select 1 from public.listings l where l.id = messages.listing_id and l.user_id = messages.recipient_id)
      or exists (select 1 from public.messages m where m.sender_id = messages.recipient_id and m.recipient_id = (select auth.uid()))
    )
  );

-- 4. Least privilege: signed-out visitors can only browse and send feedback; the app never uses "claims".
revoke insert, update, delete, truncate, references, trigger
  on public.listings, public.profiles, public.messages, public.kids, public.claims, public.reports from anon;
revoke select on public.messages, public.kids, public.claims, public.reports, public.feedback from anon;
revoke update, delete, truncate, references, trigger on public.feedback from anon;
revoke truncate, references, trigger
  on public.listings, public.profiles, public.messages, public.kids, public.claims, public.reports, public.feedback from authenticated;
revoke insert, update, delete on public.claims from authenticated;
revoke select, update, delete on public.reports, public.feedback from authenticated;
revoke delete on public.profiles, public.messages from authenticated;

-- 5. Photos stay viewable by link, but strangers can no longer list every file in the bucket.
drop policy if exists "Public read listing photos" on storage.objects;
drop policy if exists "Owners can list own listing photos" on storage.objects;
create policy "Owners can list own listing photos" on storage.objects
  for select to authenticated
  using (bucket_id = 'listing-photos' and (select auth.uid())::text = (storage.foldername(name))[1]);

commit;
