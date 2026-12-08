-- Hide supporters' Stripe ids from the public API. Run AFTER the profile-columns change is live.
revoke select on public.profiles from anon, authenticated;
grant select (id, name, neighbourhood, city, bio, supporter_tier, items_given, karma_points, created_at)
  on public.profiles to anon, authenticated;
