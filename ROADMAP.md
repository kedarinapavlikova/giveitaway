# GiveItAway feature list (Dec 2026)

Mission check for every item: **less waste, more connection, more joy.**
Ranked by value to a parent ÷ effort. ✅ = shipped in the Dec 8 hardening PR.

## Now: shipped in this PR
- ✅ Share a listing link (`/?item=…`): paste into Facebook groups and group chats; it opens that exact item
- ✅ Safety nudge in "I want this!" (porch pickup or public meetup; no home address in message one)
- ✅ "You already asked about this" hint, so parents don't double-message givers
- ✅ Listing details in the claim window: condition, sizes, pickup, who posted, and when
- ✅ "Posted 3h ago" on every card
- ✅ "Looking for" requests can be closed with **Found it!** (no fake karma for receiving)
- ✅ Empty search nudges you to post a "Looking for" request
- ✅ Kid profiles now actually use the sizes you picked (they were silently being ignored)
- ✅ Photos shrink before upload (faster on mobile data) and lose hidden GPS location data
- ✅ Real "forgot password" flow (the reset link used to go nowhere)
- ✅ Feedback form now saves for real (it only went to the browser console)
- ✅ Keyboard and screen-reader friendly: cards, chats, filter tags, Esc closes pop-ups, live toasts

## Next: high value, low effort
1. **Daily "new in your kid's size" email digest** (Resend is already set up)
2. **Mark as "Pending pickup"** so others know it's spoken for (needs a small database change first: two status rules disagree, so only `available` and `given` can be saved today)
3. **Neighbourhood on listing cards + "near me" sort** by area
4. **Giver profile peek**: tap a name to see their bio, items given, and karma tier (🌱→🌿→🌳)
5. **Admin view for reports and feedback** (simple page only you can open)
6. **Bundle posts**: "10 items, 6–12m" with one photo grid

## Later: bigger lifts
- Multiple photos per listing
- Push notifications (PWA) for new messages
- Multi-community launch with an approval queue (no free-for-all community names)
- AI photo → listing draft (snap it, it fills in the title, category, and size)
- Map view
- Native app store versions

## Housekeeping (needs Keddy, 2 minutes each)
- **Leaked password protection** needs the paid Supabase Pro plan: turn it on if we ever upgrade
- Run `supabase/migrations/20261229b_after_deploy.sql` once the security round two PR is live (swaps the guessable email password, hides Stripe ids)
- Decide what to do with the old unused `claims` table and the separate Bravery Jar tables living in this database
