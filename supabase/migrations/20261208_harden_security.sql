-- GiveItAway security hardening (Dec 8, 2026). Additive only: no data is deleted or changed.

-- 1. Lock function search paths + stop the notify trigger being callable as an API endpoint
alter function public.update_kids_updated_at() set search_path = public, pg_temp;
alter function public.notify_on_new_message() set search_path = public, pg_temp;
revoke execute on function public.notify_on_new_message() from public, anon, authenticated;

-- 2. Messages: recipients may only flip "read"; they can no longer rewrite someone's words
revoke update on public.messages from anon, authenticated;
grant update (read) on public.messages to authenticated;
alter table public.messages add constraint messages_body_len check (char_length(btrim(body)) between 1 and 2000) not valid;
alter table public.messages add constraint messages_not_self check (sender_id <> recipient_id) not valid;

-- 3. Sensible size limits on what people type (NOT VALID = only checked on new/edited rows)
alter table public.listings add constraint listings_title_len check (char_length(btrim(title)) between 1 and 120) not valid;
alter table public.listings add constraint listings_desc_len check (description is null or char_length(description) <= 2000) not valid;
alter table public.listings add constraint listings_loc_len check (location_text is null or char_length(location_text) <= 120) not valid;
alter table public.listings add constraint listings_post_type_ok check (post_type is null or post_type in ('giving','iso')) not valid;
alter table public.listings add constraint listings_status_ok check (status is null or status in ('available','pending','given')) not valid;
alter table public.listings add constraint listings_photo_ok check (
  photo_url is null
  or photo_url like 'https://rpqyszpzyivypbfykakg.supabase.co/storage/v1/object/public/listing-photos/%'
  or photo_url like 'data:image/%') not valid;
alter table public.profiles add constraint profiles_name_len check (name is null or char_length(name) <= 60) not valid;
alter table public.profiles add constraint profiles_bio_len check (bio is null or char_length(bio) <= 300) not valid;
alter table public.feedback add constraint feedback_len check (char_length(coalesce(body,'')) <= 4000 and char_length(coalesce(contact,'')) <= 200) not valid;
alter table public.reports add constraint reports_reason_len check (reason is null or char_length(reason) <= 1000) not valid;
alter table public.kids add constraint kids_name_len check (char_length(name) <= 40) not valid;

-- 4. Reports: signed-in users only, and you can only report as yourself
drop policy if exists "Anyone can insert a report" on public.reports;
create policy "Signed-in users can report" on public.reports
  for insert to authenticated with check (reported_by = auth.uid());

-- 5. Photos: you can only upload into your own folder
drop policy if exists "Auth users can upload listing photos" on storage.objects;
create policy "Auth users can upload own listing photos" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'listing-photos' and (auth.uid())::text = (storage.foldername(name))[1]);

-- 6. Anti-spam speed bumps (friendly error text is matched in the app)
create or replace function public.gia_rate_limit()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare n int;
begin
  if tg_table_name = 'listings' then
    select count(*) into n from public.listings where user_id = new.user_id and created_at > now() - interval '1 hour';
    if n >= 15 then raise exception 'Please slow down: too many posts in the last hour'; end if;
  elsif tg_table_name = 'messages' then
    select count(*) into n from public.messages where sender_id = new.sender_id and created_at > now() - interval '1 minute';
    if n >= 8 then raise exception 'Please slow down: too many messages too quickly'; end if;
    select count(*) into n from public.messages where sender_id = new.sender_id and created_at > now() - interval '1 day';
    if n >= 300 then raise exception 'Please slow down: daily message limit reached'; end if;
  elsif tg_table_name = 'reports' then
    select count(*) into n from public.reports where reported_by = new.reported_by and created_at > now() - interval '1 hour';
    if n >= 10 then raise exception 'Please slow down: too many reports'; end if;
  elsif tg_table_name = 'feedback' then
    select count(*) into n from public.feedback where created_at > now() - interval '1 minute';
    if n >= 20 then raise exception 'Please slow down: too much feedback at once'; end if;
  end if;
  return new;
end $$;
revoke execute on function public.gia_rate_limit() from public, anon, authenticated;

create trigger listings_rate_limit before insert on public.listings for each row execute function public.gia_rate_limit();
create trigger messages_rate_limit before insert on public.messages for each row execute function public.gia_rate_limit();
create trigger reports_rate_limit before insert on public.reports for each row execute function public.gia_rate_limit();
create trigger feedback_rate_limit before insert on public.feedback for each row execute function public.gia_rate_limit();
