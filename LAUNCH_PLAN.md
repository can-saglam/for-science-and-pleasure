# Launch-Ready Transition Plan

Transition CanWeGo from a two-person allow-listed app to a launchable product:
group-based data model (solo to 4 people), Sign in with Apple, a
4-items-per-category free tier with a subscription unlock, usable from any
city in the world, and the surrounding launch essentials — without disturbing
the existing Can + Joyce library.

*Drafted 25 Aug 2026. Re-cut 4 Sep 2026 for the smallest launchable slice:
Apple-only sign-in, home location instead of city editions, two-rule
membership, invite codes first, on-device-verified Plus. Everything cut is
parked in the post-launch backlog at the end. Phase 0 starts now; group work
starts after it.*

*Status, 30 Nov 2026: Phases 0–3 are done and most of 4–5; build 154 is
the latest. The phases below are kept as written; what shipped from build 84
to build 154 is in [Since build 83](#since-build-83), and what's left is
under [Still before launch](#still-before-launch). The November audit's
groups 1–10 are done; group 11 (featuring) is open.*

## Where we are (verified against the code)

The backend is a single shared pool: an email allow-list (`public.members`)
gates everything via `is_member()` RLS — every member sees every item. There
is no household/group concept, but nothing is hardcoded to two people either:
"notify partner" already means "every device except the saver's"
(`supabase/functions/_shared/notify.ts`), and `added_by_email` is attribution
only. Auth is email/password with signup disabled. That makes this a clean
transition: introduce a group axis, scope everything to it, and put sign-up,
limits, and payments around it.

## Target model

```mermaid
erDiagram
    groups ||--o{ group_members : has
    groups ||--o{ items : owns
    groups ||--o{ reminder_runs : fires
    group_members }o--|| auth_users : is
    auth_users ||--|| profiles : has
    auth_users ||--o| entitlements : holds
    auth_users ||--o{ apns_tokens : registers
```

Every new user gets a **personal group of one** at sign-up — solo use is just
a group of one, no special case. Others join by invite code, capped at 4
members. **Subscriptions belong to people, not groups**: an entitlement is a
row on the user, and a group *is* Plus whenever any current member holds an
active one. That single rule replaces every "what happens to Plus when the
subscriber leaves" case — they take it with them because it was always
theirs, and the group's status is just a query.

**Group size is part of the pricing**: solo and couples (2 members) are free;
the third and fourth member require the group to have Plus. This keeps the
core couple story — and the invite-driven growth loop — free, while
monetizing bigger groups, who are also the heavier LLM users.

**A user belongs to exactly one group at a time.** No group switcher, no
multi-group headaches — your library *is* your group's library.

## Phase 0 — This week, before any group work

Everything here is independent of groups, low-risk in the current codebase,
and either protects the migration or shrinks Phase 4 to just legal and ops.

- **Kill switch first.** A `min_build` check only protects phones that
  already have it. Ship a one-row `app_config` table and a check at the top
  of every sync in the *next* TestFlight build: a build below `min_build`
  gets a full-screen "Update Can We Go?" with an App Store button and
  **stops syncing**. Then every phone carries the safety net before the
  schema moves — the direct answer to the retired PWA replaying stale data.
- **Machine writes stop impersonating people.** `ThumbnailBackfill` and the
  enrichment tools currently set `updatedAt = .now`, which makes the sync
  engine push the *whole row* as if the user edited it — able to clobber a
  partner's edit made seconds earlier on a not-yet-pulled copy. Backfills
  and enrichment PATCH their own columns (`image_url`, `color`, `lat/lng`…)
  and leave `updated_at` alone. Only human edits bump it (and, from Phase 1,
  `updated_by`).
- **Upgrade Supabase to the paid tier.** Free projects pause after
  inactivity and the auth limits already bit once; the migrations need a
  stable project under them.
- **Duplicate detection on save**, building on the existing
  `SavedURLIndex`: same normalized URL — or same title on the same start
  date — already in the library: "Joyce saved this on Tuesday — open it?"
  with "Save anyway" as the quiet secondary action. Warn, don't block.
- **Polish pulled forward** (an afternoon each):
  - *Stale-sync banner*: no successful sync for 24 hours while online → a
    dismissible banner on the library with the reason and a retry.
  - *Search covers the journal*: done/missed items appear in a "We Did Go"
    section below active results.
  - *Gone-item taps*: a notification, widget or Spotlight tap on a deleted
    item lands on "This save was removed" with a way back — never a silent
    no-op.
  - *Accessibility pass*: Dynamic Type on cards (wrap, don't clip), VoiceOver
    labels and custom actions for swipe gestures, Reduce Motion turns
    confetti and card transitions into fades.
  - *Pull-to-refresh* on the library runs a sync, with a subtle "Updated
    just now" line.
  - *Per-category empty states* with a one-line prompt ("No gigs yet — share
    one from DICE or Songkick").
  - *Share a card as an image* (`ImageRenderer`) from the context menu —
    friends see the app's look; a small growth lever.
  - *Transport choice*: Google Maps stays the default; Settings offers Apple
    Maps or Citymapper instead, and the choice applies wherever the map
    preview or directions are tapped.
  - *Saving an already-ended event*: "This happened on 30 Aug — add it to We
    Did Go instead?" rather than a card that's instantly "Ended".
  - *Parse retry*: a transient failure retries once silently, then shows
    "Try again" on the card; the URL is never lost.
  - *Dead images*: an `image_url` that starts 404ing falls back to the colour
    block and is retried on the next backfill — never a broken image.
- **Social links: Instagram and TikTok** (bigger than the rest of Phase 0 —
  can run alongside 1a). Today `extract.ts` refuses to fetch these hosts at
  all, so the parser sees only a bare URL and the workaround is a screenshot.
  Likely the single most common source for couples, so worth doing properly:
  - *TikTok*: the official public oEmbed endpoint (`tiktok.com/oembed?url=`)
    needs no auth and returns the description, author and cover thumbnail.
    Follow `vm.tiktok.com` short links first. Description + cover image (the
    model reads the on-screen text) → venue candidates → the existing
    web-search verification path. Reliable.
  - *Instagram*, in three layers: (1) server-side, the post page's own
    `og:description` / `og:image` tags under a mobile Safari UA — the
    caption arrives as `N likes, M comments - user on date: "…"` and is
    parsed out (the `/embed/captioned/` page turned out to be a login wall
    even from a residential IP, so it isn't used). Datacenter IPs are often
    served the wall here too, which comes back as "nothing"; (2) on-device,
    the app fetches the same tags from the phone (residential IP, mobile
    UA) and forwards caption + cover to the parser — the screenshot input
    already carries this shape; (3) if both yield nothing (private
    accounts), the parser answers 422 and the app asks: "Can't read this
    post — add the place's name after the link, or share a screenshot."
    Reels use the cover image the same way. Cover URLs from both CDNs carry
    expiring signatures: they feed the model and the accent colour, never
    the stored thumbnail — that comes from the official site as usual.
  - Facebook events are treated as Instagram layer 3 for now.
  - Expectation: venue, area, category and often a date from captions;
    price and booking come from the web-search step, as today.

## Phase 1 — Groups in the database (invisible to you two)

Two migrations, deliberately. **1a is additive and reversible**: it creates
the tables, adds a *nullable* `group_id`, backfills, and leaves RLS exactly
as it is — nothing about who can read what changes. The iOS build that sends
`group_id` ships against 1a and runs for a week. **1b flips security**: RLS
moves to `is_in_group`, `group_id` becomes non-null, and `min_build` is
raised so no pre-group client can write. Separating the schema change from
the security change is what makes "invisible to you two" a promise rather
than a hope.

### 1a — Additive

- New migration: `groups` (with a `home` — see below), `group_members`
  (user_id, group_id), `profiles` (user_id, display_name, avatar_colour —
  replaces `members`, seeded from its `display_name` for you two),
  `entitlements` (user_id, tier, source, expires_at); add nullable
  `group_id` and `updated_by` to `items`, add per-group `digest_schedules`
  alongside the singleton for now; key `apns_tokens` by user.
- **Creating a group creates its digest row** (default day, home timezone)
  in the same transaction, so a solo user gets the weekly digest without
  ever opening Settings.
- **Home location, not city editions.** The app works from anywhere on day
  one. Each group has a `home`: locality, country, timezone, and a
  coordinate — filled automatically at onboarding by reverse-geocoding the
  device location (`CLGeocoder` returns all four), and editable as free text
  in My group ("Lisbon, Portugal"). There is no curated city list and no
  `supported_cities` table. Home does three jobs and nothing more:
  - **Parsing context**: the LLM prompts (`extract`, `locate`, `suggest`)
    receive "the user lives in {locality}, {country}" instead of a hardcoded
    London, and the geocoder appends "{locality}, {country}" only when an
    address doesn't already name a city. Out-of-home results that match the
    address are trusted — a Paris save from a London group pins in Paris,
    never force-pinned home. Data is never blocked for being far away.
  - **The clock**: digest send times, "Today" / "Last Day" / "Ended", the
    This Week bucket and the widget all evaluate in the home timezone, so
    a shared library reads identically on every member's phone wherever they
    are. Dates *format* in the device locale ("Sun 30 Aug" vs "Aug 30"). The
    widget snapshot carries the home timezone so its labels agree with the
    app's when travelling.
  - **The map**: opens on the user when they're within ~100 km of home, on
    home when they're further away. Distance chips hide beyond ~100 km.
  - Price examples in prompts use the home country's currency symbol. UI is
    English-only at launch; the LLM already reads foreign-language pages and
    summarizes in English.
  - Changing home shows a confirm sheet spelling out what changes (parsing
    context, map default, digest clock) and what doesn't (every saved pin
    keeps its coordinates).
  - **Home must be the city, not the borough.** `CLGeocoder` can return
    "Richmond" or "Croydon" as the locality for a London address, and
    appending ", Richmond, United Kingdom" to a Shoreditch address would
    geocode *worse* than today's ", London". So detection is always shown for
    confirmation ("Your home is Richmond — right?") with the suggestion to
    use the wider city, and the free-text field is the fix. Where the
    placemark carries a larger `administrativeArea` metro name, it is offered
    as the default.
  - **Parse-quality gate.** Before the prompts change, replay a batch of the
    existing library's URLs through the parser with the London home string
    substituted in ("London, United Kingdom", home currency, home examples)
    and diff the resulting cards — title, venue, area, dates, price,
    coordinates — against what's stored. The change ships only when the
    diff is noise. Same harness is then reused to spot-check a few
    non-London homes.
- **Data migration**: `pg_dump` first. Then create the "Can & Joyce" group
  with home = London, backfill `group_id` on all existing items, copy your
  digest schedule into its per-group row, and seed a comped `founder`
  entitlement on each of your two users so the group is never limited.
- `updated_by` is stamped by every *human* client write (never by
  backfills — see Phase 0) and feeds an "Edited by Joyce · yesterday" line
  in item detail — the next phantom-write investigation becomes a one-line
  query.
- iOS sync (`SupabaseSync.swift`) sends/receives `group_id`; the app keeps
  working identically for you throughout. Ship it, watch it for a week.

### 1b — Flip security

- Rewrite RLS from `is_member()` to `is_in_group(group_id)` on items and
  friends; `group_id` becomes non-null; membership-count trigger enforces the
  4-person cap. Retire the singleton `digest_schedule` and `members`.
- **Ships with a tested down-migration.** The RLS flip is the one step that
  can lock you out of your own data; the revert script
  (`supabase/rollback/0017_groups_flip_down.sql`) was run against a staging
  copy of production *before* 1b went up, so rolling back is minutes, not a
  scramble. To revert: run it with `supabase db query --linked -f`, redeploy
  the edge functions from the commit before 1b, lower `min_build` if raised.
- Raise `min_build` to the 1a client so nothing older can write.
- Update edge functions that use the service role to scope by group:
  `notify.ts` (notify group members, not "all tokens"), `send-digest` (loop
  groups, one digest per group on its own schedule and timezone), `ingest`,
  `calendar`, `suggest`.
- Calendar (ICS) feeds get a **per-group secret token**, rotated whenever a
  member leaves — a departed member's subscribed calendar URL must stop
  leaking the group's saves.

## Phase 2 — Accounts: Sign in with Apple

- **Apple only.** Every iOS user has an Apple ID; adding Google would bring an
  SDK, provider config and the duplicate-accounts problem for no reach.
  Native `ASAuthorizationController` produces an identity token exchanged at
  Supabase's token endpoint (`grant_type=id_token`) — this drops straight
  into the existing session machinery in `SupabaseAuth.swift`.
- **Merge your own accounts on day one.** Supabase links an Apple identity
  to an existing account automatically when the emails match and are
  verified. So the day this ships, you and Joyce sign in with Apple using
  your real emails — *not* Hide My Email — and your accounts, history and
  group carry over. Once both are linked, email/password is switched off
  entirely rather than kept alive as a permanent special case.
- **Capture Apple's name on the first sign-in.** Apple returns the full name
  exactly once — the first authorization — and never again. Write it to the
  display name immediately, before onboarding renders, so a killed app
  mid-onboarding can't lose it.
- On first sign-in: create the personal group, then onboarding — a short
  welcome, confirm display name, **detect home** (location permission asked
  here with a one-line reason; declined → type it), "start solo or join with
  a code", notification permission priming. Joining by code skips the home
  step — you inherit the group's.
- **A second device skips all of that.** Sign-in checks for an existing
  `group_members` row first; if there is one, the app restores name, group
  and home and lands straight in the library. Onboarding is for new people,
  not new phones.
- **Display names can't be empty.** If Apple withheld the name and the user
  skips, onboarding insists on one before continuing — "Someone added…"
  never appears.
- **Ambiguous typed homes** ("Springfield", "Richmond") show the top matches
  with their countries to pick from; the first result is never taken
  silently.
- **Apple ID revoked from iOS Settings**: on launch the app checks
  `getCredentialState`; if revoked, it signs out cleanly and keeps unsynced
  local edits for after the next sign-in.
- **Session refresh fails mid-life** (revoked refresh token, long dormancy):
  a re-auth sheet appears over the app; the local store is never wiped, and
  dirty rows push once the new session exists.
- **Guided first save with their own link**: onboarding ends with the
  share-sheet lesson (see below) and a "paste any link" field, so they reach
  the library with a card already in it and the core loop understood. No
  sample links. Proper empty states behind that for the other tabs.
- **Teach the share sheet.** Most people never discover "Share → Can We Go?"
  on their own. A short animated hint (Safari share button → our icon) is an
  onboarding step *and* a card on the library until the first
  share-extension save lands, then disappears for good.
- **Identity**: attribution moves from `added_by_email` to `user_id` — Hide
  My Email produces relay addresses, so emails stop being meaningful.
  Display names (in `profiles`) carry all user-facing attribution.
- **Account deletion in-app** (App Review requirement): a delete-account edge
  function removes the user and their membership. If they were the last
  member, the group and its items go too — so the flow offers **Export my
  data** before the final confirm. If others remain, their saves stay and
  the deleted user's `profiles` row becomes a **"Former member" tombstone**
  (name and colour cleared, id kept) so "Added by" and "Edited by" never
  render blank.

## Phase 2b — Inviting people and "My group"

### Inviting someone

- Entry points: a "My group" section at the top of Settings, plus a gentle
  nudge on the first-run library: "Using this together? Invite them."
- **Invite** creates a 6-character code (e.g. `KV7-P2M`) in a `group_invites`
  table (code, group_id, created_by, expires_at, revoked). Codes live 7 days,
  are multi-use until the group is full, and are revocable from the same
  screen. Anyone in the group can invite.
- The invite sheet shows the code big and copyable, plus a share-sheet
  message: "Join me on Can We Go? — code KV7-P2M" with the App Store link.
  **Codes are the mechanism at launch; universal links come later.** Fix the
  link format (`/join/KV7P2M`) now so links slot in without changing codes.
  (The domain became `wegocan.com`; universal links shipped in build 129.)
- **Clipboard detection.** The join screen (and onboarding's "join with a
  code") uses `UIPasteboard.detectPatterns` to notice a code on the
  clipboard and offer "Join KV7-P2M?" — without triggering iOS's paste
  banner, since nothing is read until the user confirms.
- The join screen shows what you're agreeing to: group name, member names,
  "You'll share one library — everyone sees and edits everything."
- **Dead ends are screens, not errors.** Expired, revoked, full-group and
  unknown codes each get a plain explanation ("This invite has expired — ask
  Joyce for a new one") with manual entry right there. Entering your *own*
  group's code opens My group instead.
- **Free groups cap at 2 members.** Inviting a third shows the Plus upsell
  instead of a code; the membership function enforces the 2-free/4-plus rule
  at join time, never trusting the client.

### Two rules for joining and leaving

1. **Joining moves your saves in.** Your solo items become the group's
   (active and journal alike); your empty personal group is dissolved. If
   the group already has an item with the same normalized URL, the group's
   copy stays and your notes are appended. Joining a free group whose
   categories are at the cap: your items still come along — the cap gates
   *new* saves, never existing data.
2. **Leaving gives you a fresh personal group, and the group keeps
   everything.** The leave sheet asks one question: **"Keep a copy of the
   group's saves?"** — Yes copies the whole library (active and journal)
   into your new solo group; No starts you empty. Either way nothing leaves
   the group. Warnings inline: if you're the only member with Plus, the
   group loses it when you go; if you're the last member, the group simply
   becomes your personal group (nothing is deleted).

- **Already in a group and joining another?** One flow: the leave question,
  then the join — performed atomically by the membership function so nobody
  is ever groupless mid-way.
- **No roles.** There is no owner; anyone can rename the group, anyone can
  invite, and you can only remove yourself. If someone needs to go, the
  others leave and regroup.
- **The departed member's app copes.** Their next sync sees the membership
  change (403s on the old group, a new personal group in `group_members`).
  The sync engine treats this as a state, not an error: swap the local store
  to the new group, show one sheet ("You've left Can & Joyce"), carry on.
  The swap also rebuilds everything derived from the library — Spotlight
  index, widget snapshot, `SavedURLIndex`, image cache — so the old group's
  saves stop surfacing in system search and on the home screen.

### My group (top of Settings)

- **Group card**: group name, member list with initials-avatars and display
  names, a "Plus" badge on whoever holds a subscription, member count
  (2 of 4), home location.
- **Groups name themselves.** "Can & Joyce", "Can, Joyce & Sam" — updating
  as people join or leave until someone renames it, at which point the name
  is pinned. A solo group is "Can's saves".
- **Avatar colours.** Each member gets a colour from a fixed palette at join
  time (first unused in the group), so two "Sams" stay tellable apart.
- **Lengths**: group names cap at 30 characters, display names at 24; both
  trimmed and emoji-safe (grapheme count, not bytes).
- **Your name**: editable display name — feeds "Added by …" on cards and the
  "X added: …" pushes.
- **Invite someone** (while under 4) and a **pending invite** row with revoke.
- **Leave group** (the sheet above).

### Edge rules

- Digest and "X saved …" pushes always derive recipients from
  `group_members` → `apns_tokens`, so join/leave need no notification
  bookkeeping. Bulk writes by the membership function (join moves, leave
  copies) never fire "X added…" pushes. Pushes carry a `threadIdentifier`
  per group so a burst stacks into one notification group.
- **Last seat race**: two people redeeming the final seat at once — the
  membership function takes a row lock on the group; one joins, the other
  gets the "full" screen. Covered by a test.
- **Long-dormant device**: a phone offline for weeks with dirty rows, whose
  owner has since left the group from another device. On reconnect the
  membership-change state runs *before* push: dirty rows belonging to the
  old group are re-homed into the new personal group (if they're the
  user's own saves) or discarded — never pushed cross-group.
- Plus is derived, never moved: `group_is_plus(group_id)` is "any current
  member holds an active entitlement". When the last such member leaves,
  the group drops to free — over-cap categories keep their items but block
  new saves until under the cap or someone subscribes. Nobody is ever kicked
  and nothing is ever deleted by a downgrade.
- Every join and leave runs through one `group-membership` edge function
  (service role) — the single place the invariants live: cap of 4,
  one-group-per-user, item moves/copies, invite validation, ICS token
  rotation.
- **That function gets tests.** There is no iOS test suite and this plan
  doesn't start one — but pure server logic holding every invariant is
  exactly the code that should have a dozen Deno tests: cap of 4 (free 2 /
  Plus 4), one group per user, atomic leave-and-join never leaving a user
  groupless, copy-on-leave leaving the group untouched, URL dedupe on join,
  expired/revoked/full/own-code paths, ICS token rotation.

## Phase 3 — Free tier + Plus (lite)

- **Free until it matters.** No paywall at sign-up, no trial prompt, no
  card on file — the app is simply free to use. Money is only ever mentioned
  at two moments: saving a 5th item into a category, or inviting a 3rd
  member. Everything else, AI included, stays free forever.
- **Limit**: 4 *active* items per category (the library's sections —
  Exhibitions, Restaurants, Gigs…) per group. *Active* means saved and not
  yet ended: done, missed and deleted items never count, so nobody has to
  tidy their journal to make room. (For scale: the founding library has 41
  active saves across 12 categories and only three categories — exhibitions,
  restaurants, festivals — would ever have met the cap; the other nine sit at
  1–3.) A soft nudge by design — recategorizing to dodge it is accepted.
  Enforced server-side with a DB trigger (so the share extension and every
  client obey it), mirrored client-side with a friendly paywall sheet.
- **Upgrade any time, unprompted.** A "Can We Go? Plus" row in Settings and
  a button on the My group card open the same paywall sheet, so someone who
  simply wants to support the app or pre-empt the limit never has to hit it
  first.
- **The trigger counts transitions, not just inserts.** The obvious dodge is
  mark done → save something new → put the old one back: six active. So the
  trigger fires on any row *becoming* active (INSERT with status saved, or
  UPDATE done→saved) and ignores the sync engine's routine upserts of rows
  that were already active (`merge-duplicates` is an UPDATE in disguise).
  The count it compares against excludes ended items (`ends_on` before
  today in the group's home timezone).
  Over-cap rows that already exist are never rejected — only the transition
  is.
- **The trigger stands aside for the membership function.** Joining moves
  saves in and leaving may copy a whole library out; both are bulk writes by
  the service role, and a leaver copying 41 saves must not be told
  "Exhibitions is full". The function sets a transaction-local flag
  (`set local app.bypass_cap = on`) that the trigger honours; nothing a
  client can send sets it.
- **The cap is visible before it bites**: free groups' category headers carry
  a quiet "3 / 4" chip.
- **Parse first, paywall second.** Hitting the cap never blocks the parse:
  the user sees the finished card — photo, dates, venue — *then* the paywall
  ("Gigs is full. Plus removes the limit."). Seeing exactly what they'd be
  saving is the best moment to ask.
- **The share extension never loses a save.** A capped (or offline) save is
  parked in the shared inbox and the extension says so ("Saved to your inbox
  — open Can We Go? to finish"); the app shows the paywall when it drains the
  inbox.
- **CanWeGo Plus: £2.99/month or £21.99/year, 7-day free trial** — but with
  **no App Store Server Notifications webhook**. StoreKit 2 verifies
  transactions on-device and reports renewal state (including grace
  periods) itself. The subscriber's app posts its signed transaction JWS to
  a small `record-entitlement` edge function, which verifies the signature
  and writes *the user's* `entitlements` row (tier, expires_at, source).
  Other members see Plus through `group_is_plus`. The app re-posts whenever
  StoreKit reports a change, so lapses and renewals propagate within a
  foreground of the subscriber's phone. If a member opens the paywall in a
  group that is already Plus, it says who's covering it instead of
  double-charging — one query, no special state.
- **Nightly re-verification.** A cron calls the App Store Server API for
  every active entitlement (by original transaction id) and updates
  `expires_at` — so a lapsed subscriber whose phone never opens still drops
  within a day, without needing the webhook.
- **Paywall hygiene**: Restore Purchases and Manage Subscription (deep link
  to the App Store's subscription sheet) on the paywall and in Settings —
  App Review looks for both. All prices come from `displayPrice`; no "£2.99"
  string exists in the app.
- **All AI features stay free** — the free/paid line is capacity (items,
  group size), not intelligence. Cost protection comes from quotas:
- **Daily adds** (4 Oct, replacing a per-call AI quota nobody could see):
  **10 new saves a day per person free, 50 with Plus**, a count of saves
  rather than attempts. Behind it, a hidden ceiling of 20 / 100 lookups a
  day in `_shared/quota.ts`, and repeated vague searches are turned away
  before they spend one.

## Phase 4 — Launch polish

- **Positioning**: "your city, planned together" — London as the marketing
  hero, available worldwide from day one because home is wherever you are.
- Legal/App Store: privacy policy + terms URLs, App Privacy labels (accounts,
  location-when-in-use, photos), screenshots, description.
- **Analytics: Apple-only** — Xcode Organizer crashes and App Store Connect
  metrics, no third-party SDKs.
- **Export my data** in Settings: a JSON of the group's items (active +
  journal, with notes and attribution) via the share sheet.
- **App Review kit**: a permanent demo group with seeded saves and a
  never-expiring invite code, so reviewers can walk invite → join → shared
  library alone. **No credentials, ever**: reviewers sign in with their own
  Apple ID and the review notes carry only the invite code. (Lesson from
  8 Sep: the real account's password sat in TestFlight's "Sign-in required"
  for a month, and Apple's automated build runs signed in daily and marked,
  edited and deleted real saves.) The demo group is a sandbox by
  construction — a nightly job re-seeds its items, drops every member but
  the demo owner (so reviewer Apple IDs don't fill the 4-seat cap) and
  prunes the orphan personal groups those sign-ins create. It is free-tier
  and seeded with **exactly four exhibitions**, so the reviewer meets the
  paywall on the fifth save and can exercise the sandbox purchase without
  hunting for it.
- **External TestFlight beta** for a few weeks with the real paywall active
  (TestFlight makes purchases sandbox/free anyway).
- **Apple Small Business Program**: enrol before the first sale — 15%
  commission instead of 30% for the first $1M, free, one form in App Store
  Connect. Enrolment applies from the next fiscal month, so do it early.
- Ops: production APNs key check (Supabase is already on the paid tier from
  Phase 0).
- **Venue photos for Maps pins (Google Places fallback)**. A Google Maps
  share never fetches the Maps page (JS-only, and the only image is the
  Maps icon), so a pin's thumbnail can only come from the official site the
  model finds by web search, or Wikipedia. Both miss often for small,
  new or badly-indexed places (16 Sep: Londöner by Best Mangal has a site
  with a fine og:image, but its `<title>` is the Squarespace placeholder
  "Your Site Title", so search never surfaced it and the card shipped
  blank). Fix: when a Maps pin ends with no image, ask Places API (New)
  for the place's own photos. Three calls, two of them free: Text Search
  restricted to IDs (free, unlimited; the new API doesn't take the `ftid`
  in the redirect URL, so look up by name + address) → Place Details with
  the `photos` field (in the IDs Only SKU, free, unlimited) → Place Photos
  media for the first photo (1,000 free/month, then $7 per 1,000, so 0.7¢
  a card). Runs only on the no-image path, so the bill is a few cents at
  hundreds of pins a month and ~$60 at 10,000. Needs a Cloud project +
  billing account + a key restricted to Places API (New) and stored as a
  Supabase secret (`GOOGLE_PLACES_KEY`), with a daily quota cap and a
  budget alert on the key. Two policy obligations: show
  `authorAttributions` wherever the photo appears (a "Photo: Sita via
  Google" line on the detail page; new `image_attribution` column carried
  through sync) and note that Places content isn't meant to be cached
  past 30 days, which storing `image_url` technically stretches. Backfill
  the existing image-less Maps cards once it's live. New customers get a
  $300 credit for 90 days; enrol when the beta opens, not before.

## Phase 5 — iOS 27 (before launch, for featuring)

Apple features apps that make early, good use of what it just shipped, and
WWDC26's push is Siri through App Intents and the Foundation Models
framework. The app uses almost none of it today (one static widget, a plain
`CSSearchableItem` index, TipKit, StoreKit). Seven pieces, in build order:
each one reuses the last, so the entity work in 5.2 pays for 5.3, 5.4 and
5.7. Once the set is in TestFlight, file a **Featuring Nomination** in App
Store Connect (App → Nominations) naming the iOS 27 features, as far ahead
of the launch date as possible.

Deployment target stays **iOS 26**, with iOS 27 features behind
`#available(iOS 27, *)`: App Intents, widgets and Live Activities work on
both, and only the semantic index, view annotations, image prompts and
Private Cloud Compute need 27. Revisit if the gating gets noisy.

- **5.1 Widgets you configure — dropped (24 Sep).** The widget stays as
  it is in build 78, plus a **next** button on medium and large
  (`NextSaveIntent`, runs in the widget, steps the hour's pick on by one
  for every size). The "Show" picker (events / closing soon / this week /
  places / one category) was built and is shelved in `git stash`
  ("Phase 5.1 widget filters (shelved)"); no Been there button.
  *Update, 25 Nov (build 150):* Edit Widget now offers **Show** (everything,
  events, places, planned) and a **category**, so the home-screen widget is
  configurable after all; widgets already placed keep showing everything.
- **5.2 Siri and Spotlight know your saves.** A `SaveEntity`
  (`AppEntity` + `IndexedEntity`, id = the item's server UUID, so it is
  also a `SyncableEntity` across devices) replaces `SpotlightIndex`'s
  hand-built items and lands in the semantic index: "What's on this
  weekend from Can We Go?", "Open the ramen place Laura saved", "What's
  closing soon?". Intents: open (the `system.open` schema), mark been,
  remind me, save a link. App Shortcuts phrases for the common ones.
  `.appEntityIdentifier` on library rows and `userActivity` on the detail
  sheet, so "remind me about this" works on what's on screen. No schema
  domain covers events and places (calendar is for calendar apps), so
  these are plain intents over indexed entities; adopt a domain if Apple
  adds one. Tested with `AppIntentsTesting`, then Shortcuts, Spotlight,
  Siri.
- **5.3 Save a poster with Visual Intelligence.** Point the camera at a
  gig poster or exhibition banner, or screenshot one: Can We Go appears in
  the results with the saves that match it (labels and on-image text
  against titles and venues) and a **Save to Can We Go** result whose open
  intent drops the image into the composer — the existing screenshot
  parse, so it counts against the AI quota like any save. A
  `semanticContentSearch` intent gives "More results" in the app's search.
- **5.4 Instant draft while saving.** On Apple Intelligence devices, a
  screenshot or pasted text gets an on-device draft card at once (the
  on-device model, with the image as an attachment, filling a `@Generable`
  card: title, venue, dates), replaced by the server's card when it
  lands. Offline, the draft is kept and parsed when the phone is back
  online. Other devices keep today's flow.
- **5.5 Plan our day.** "Saturday afternoon in Soho": a
  `LanguageModelSession` on `PrivateCloudComputeLanguageModel` with tools
  over the group's saves (dates, hours, area, pins, distance) returns a
  `@Generable` plan of two to four stops with times and walking gaps,
  shareable as text or a card. Free at our size: PCC costs nothing to
  Small Business Program apps under 2M first-time downloads (so enrol
  early, already in Phase 4). Hidden on devices without Apple
  Intelligence. Checked with the Evaluations framework (stops really
  open, in range, from the library) before it ships. Open question:
  free, or Plus.
- **5.6 A Live Activity on the day.** On a day with a reminder, or after
  "We're going today", the Lock Screen and Dynamic Island show the venue,
  opening hours or last entry, and a Directions button (the transport app
  from Settings), ending when the venue closes. `send-reminders` can
  push-start it with a push-to-start token, so it appears even if the app
  isn't open. Includes the new landscape Dynamic Island layout.
- **5.7 Localisation.** String Catalog for the app and extensions, first
  translations by Xcode 27's agent into French, German, Spanish, Italian,
  Portuguese and Japanese, each read by a native speaker before release.
  The parser writes summaries in the saver's language (the prompt already
  carries the home), and the App Store listing is localised too. Last in
  the order, once the strings from 5.1–5.6 have settled. Each language
  also opens featuring in that region's App Store.

## What stays untouched

The existing Can + Joyce library, history, digest, and sign-ins keep working
through every phase — Phase 1's migration is the only moment the data is
touched, and it's a backfill, not a rewrite. The founder entitlement means the
paywall never appears for the founding group.

## Suggested order

Phases are sequential (0 → 1a → 1b → 2 → 3 → 4 → 5); each leaves the app
shippable to TestFlight, so daily use continues while it transforms.
Phase 5 can start alongside Phase 4's paperwork: it touches only the app
and one function (`send-reminders`).

## Checklist

### Phase 0 — this week
- [x] `app_config.min_build` + forced-update screen, shipped to TestFlight before anything else (build 36)
- [x] Backfills/enrichment PATCH their own columns; only human edits bump `updated_at`
- [x] Supabase paid tier (Pro, 7 Sep); `min_build` armed at 38
- [x] Duplicate detection on save (URL or title+date), warn not block
- [x] Stale-sync banner
- [x] Search includes the journal
- [x] Gone-item states for notification/widget/Spotlight taps
- [x] Accessibility pass (Dynamic Type, VoiceOver, Reduce Motion)
- [x] Pull-to-refresh; per-category empty states; share card as image
- [x] Transport choice in Settings (Google Maps default; Apple Maps / Citymapper)
- [x] Ended-event save → offer We Did Go; parse retry + "Try again"; dead-image fallback
- [x] Social links: TikTok oEmbed; Instagram og: tags → on-device fetch → ask; short-link resolution

### Phase 1a — additive
- [x] Backup — JSON dump of every table + auth users via the API (no Docker/pg_dump on this Mac), `~/Backups/canwego/20260907-1731`
- [x] Groups schema (with `home`), `profiles`, per-user `entitlements`, nullable `group_id`, `updated_by`, per-group digest rows (created with the group), Can+Joyce backfill — RLS untouched (`0016_groups_additive.sql`, applied 7 Sep; 58/58 items backfilled, founder entitlements seeded)
- [x] Parse-quality gate — `supabase/tests/parse_gate.ts`, 8 Sep: 14 library URLs replayed through the home-string prompts, 10 clean / 2 wording / 2 where the *stored* card or the source page was what had changed; Lisbon spot-check right (€, Lisbon coords, London URL left in London)
- [x] Home plumbed through prompts and geocoder — `_shared/home.ts` (`groupHome`, `priceExamples`, `geocodeNearHome`: home appended only when the address names no city, bare fallback so a Paris address lands in Paris); parse/locate/suggest/ingest/calendar/digest read the caller's group home, London when there's only the secret. iOS sends the session token to parse/locate so the server knows the group. Digest scheduler was already per-group (1b)
- [x] Time labels, This Week, digest weekend, last-chance nudges all measured on the home clock (`DayString` takes its zone from `HomeStore`, cached in the App Group; the widget's labels come from the app so they follow); saved days render in the home zone and the device locale (`DayString.text`). Verified in the simulator with a Pago Pago group: a London "yesterday" read "Today", London "today" read "Happening tomorrow" (build 43)
- [x] Map opens on the saves around home (a lone far-away pin no longer zooms the library out), plus the user when within 100 km of home; empty library opens on home. Distance chips already hid beyond 100 km
- [x] "Edited by" line from `updated_by` (build 40)
- [x] iOS sync carries `group_id` end to end — build 40, 7 Sep. The week-long soak was replaced (at Can's call) by a full rehearsal on a throwaway staging project: production restored from the JSON backup, 46-check RLS battery with real JWTs (Can, Joyce, a stranger) run in the 1a state, after the flip, after the rollback, and after re-applying

### Phase 1b — flip security
- [x] RLS → `is_in_group`; `group_id` non-null; `created_by` added and backfilled; 4-member trigger; retire singleton digest schedule, `members`, dead `digests`/`push_subscriptions` (`0017_groups_flip.sql`, applied 7 Sep, ledger 0017)
- [x] Down-migration written and tested — `supabase/rollback/0017_groups_flip_down.sql`; on staging: 1a green → up → 1b green → down → 1a green → up → 1b green
- [x] Raise `min_build` once both phones report build ≥ 43 — raised to 60 on 19 Sep (phones on 62 and 64). From build 43 each device registers its build (`select user_id, max(build) from apns_tokens group by 1`), so this no longer needs asking in person
- [x] Scope edge functions by group — `_shared/groups.ts` (`resolveCaller`, `groupForFeedKey`, `groupForEmail`, `groupTokens`); notify, notify-save, parse, locate, suggest, ingest, calendar, digest, send-digest (per-group runs in the group's timezone, `digest_runs` keyed by group + week); 23-check function battery on staging
- [x] Per-group ICS token (`groups.feed_token`); the old shared key is retired (27 Sep: it opened the oldest group and couldn't rotate), so only a group's own token opens its feed — rotation on leave lands with Phase 2b
- [x] iOS build 41: `digest_schedules` per group, `created_by` synced, "Added by" from profiles, `members` gone from the client

Post-flip hardening, 7 Sep evening (all green):
- [x] Production stranger probe — 33 checks with a throwaway account: reads nothing, writes nothing, can't join a group or grant itself Plus, anon gets nothing, every function gate holds (`supabase/tests/stranger_probe.py`, re-run after 0018)
- [x] Fresh-database replay 0001→0018 on an empty project, then rollback + `--include-all` re-apply; project deleted
- [x] `0018_revoke_anon.sql` — anon has zero grants on public tables/sequences/functions, defaults too (RLS already denied; this makes a future `to public` policy harmless). Applied to production
- [x] Unit tests: digest window/timezone/week arithmetic (`_shared/schedule.ts`, extracted from send-digest) and group fallbacks (feed key, tokens-minus-sender, display names, email→group); 24 Deno tests. CI now type-checks every function and checks migration numbering
- [x] Forced digest run on production through the per-group path: 53 sent / 0 gone / 0 failed
- [x] Batteries + runbook committed under `supabase/tests/` — every future RLS/drop/NOT NULL migration gets the same up/down/up rehearsal
- [x] One APNs token per device — `0019`/`0020`: `register_apns_token(token, device_id, build, platform)` replaces the device's row and sweeps the account's legacy device-less rows (phones only; simulators never sweep a phone's token). The 56 simulator leftovers go the first time Can's phone runs 43

Found on 8 Sep, from the "missing events" report: ~70 one-shot password sessions on Can's account since 7 Aug, all from Apple's `139.178.128.0/17`, each launching a random old TestFlight build and never refreshing again — Apple's automated build runs, signed in with the real credentials that sat in TestFlight's "Sign-in required". 25 item changes landed within minutes of those logins (Carnival done at 7:13am, Donald Locke, GLUE Book Fair and Lawrence Abu Hamdan deleted, Festival of Print done a month early). Credentials removed from ASC, password rotated, sessions revoked, six definite items restored. The rule that falls out: **no real account is ever named in App Store Connect** — see the App Review kit.

Places vocabulary, 8 Sep: a gallery homepage saved as a place was filed as `exhibition` between the restaurants. Categories are now two lists keyed by kind (`_shared/categories.ts`: places get gallery/museum/park/shop/venue) with a normaliser behind the model; map pins and headers pick their glyph by category, not tab; the tab is **The Spots** with a map pin — "The Fuel" and the cutlery had quietly promised Places = food.

Found by the rehearsal, fixed before production: tokens registered between 1a and 1b had no `user_id` (NOT NULL would have failed — 0017 now backfills); the 1a mirror trigger's unfiltered UPDATE was rejected by safeupdate, so changing the digest time in build 40 never worked (1b removes the singleton); `gen_random_bytes` needs the `extensions.` prefix; `is_member()` had to go after its own table.

### Phase 2
- [x] Sign in with Apple via Supabase id_token exchange — build 45. Provider enabled with the bundle id as client id (`supabase config push`, no secret: native flow only); `com.apple.developer.applesignin` entitlement; nonce hashed into the request, raw to Supabase. Sign-ups stay closed for now, so Apple only gets in when its verified email matches an existing account (auto-link) — the screen says so instead of GoTrue's "Signups not allowed". Email/password sits behind "Sign in with email instead"
- [x] Merge Can + Joyce accounts via Apple with real emails; then disable email/password — both Apple identities linked by 19 Sep; the email provider is off on the hosted project (`email_provider_disabled`) and Apple sign-ups are open (`[auth] enable_signup = true`). Can's account email moved to his Apple Account address `cansaglam@konsider.it` (8 Sep, admin update, confirmed) so the first Apple sign-in links rather than being refused; 0022 lets the Shortcut's baked-in `added_by` (`cansaglam@gmail.com`) still resolve through item history. Joyce's stays `joycechoong@hotmail.sg` unless her Apple Account differs
- [x] Home confirmation step in onboarding (city not borough; metro name offered as default; free-text fix) — the home page detects or takes a typed city and offers the wider one ("Richmond is part of London. Use London instead"); editable later in My group (`HomeCitySheet`)
- [x] Persist Apple's one-time full name before onboarding renders — `MembersStore.claimDisplayName` (fill-only: never overwrites a chosen name) runs inside the sign-in, short style ("Can")
- [x] Onboarding: personal group, display name (required), home detection (or typed; ambiguous → pick), solo/join, notification priming; skipped on a second device — `OnboardingView` pages welcome → together → home → name → code → save → joined → notify; a second device with a group lands in the library
- [x] Apple ID revocation check on launch (`AppleSignIn.checkCredentialState`: revoked/notFound → sign out, local store untouched; offline leaves it alone). Re-auth on refresh failure: a 4xx on renewal already signed out; the sign-in screen now explains it ("Your session expired — sign in again to keep syncing. Everything you saved is still here.") — `SupabaseAuth.sessionExpired`, cleared by the next sign-in. The SwiftData store is never touched by sign-out
- [x] "Former member" tombstone on account deletion — 0021: `profiles` no longer cascades from `auth.users` and item attribution stops being a FK, so the row (id kept) outlives the account; the profiles read policy also covers anyone who saved/edited one of the group's items. Clearing name/colour + `former_at` is the delete-account function's job (Phase 4)
- [x] Guided first save with own link; share-sheet teaching (onboarding step + library card, gone once a share-sheet save lands)
- [x] Invite codes + share-sheet message; `/join/CODE` format fixed (`JoinGate` reads `canwego://join/…` and, since build 129, `https://wegocan.com/join/…` as a universal link)
- [x] Join screen, clipboard code detection (`hasStrings`, no paste banner until confirmed), dead-end screens (expired/revoked/full/unknown/own)
- [x] Two-rule membership (server): `membership_join` moves saves in with URL dedupe (twin keeps its row, gains the notes) and dissolves the emptied personal group; `membership_leave` provisions a fresh personal group (home + digest time inherited), copies the library on request, rotates the feed token; leaving a shared group *for* another is one call (`join` with `keep_copy`). iOS flows still to build
- [x] Sync handles membership change as a state (9 Sep): the local store is *owned* (`GroupStore.libraryGroupId`/`libraryUserId`, recorded only after a successful pull) and `SupabaseSync.sync` is the single place that replaces it — when the owner isn't the signed-in account (decidable offline), the group changed (card refresh), a store nobody had claimed (pre-ownership installs, incl. iCloud-era duplicates), or a leave just happened (`replaceLibrary`). Order: salvage-push this person's own unsynced edits (403s set aside) → close item sheets → wipe → pull → record owner → rebuild Spotlight/widget/URL index/last-chance notifications, members/home/digest. Same-account changes get one "Now showing X" notice; account switches are silent behind the first-pull curtain. Leaving flushes edits *before* the server call. 403 on push now quarantines the row instead of freezing the cursor. **The SwiftData store is no longer mirrored to iCloud** (`cloudKitDatabase: .none`, same store name): the mirror resurrected old libraries after reinstall/account change and produced the duplicates seen on 9 Sep; Supabase is the one source of truth
- [x] My group in Settings (build 47): auto name + pin/rename (blank → back to auto), members with palette avatars, "2 of 4 · London", Plus pill, your own display name (24 scalars, grapheme-safe), Invite someone → code sheet (Share primary, Copy), pending codes with "n days left" + cancel (swipe/long-press), Leave group with "Leave and keep a copy / Leave with an empty library" (both leave; nothing leaves the group), Plus-only warning. Presenters hang off the Settings list (`GroupUI` + `GroupPresentations`), not lazy rows. 0023: `membership_preview` stops returning the group's other live codes/id (a cancelled code could read out a live one); `user_is_plus`/`group_is_plus`/`group_auto_name` no longer executable by client roles
- [x] `group-membership` edge function (build-independent; deployed 8 Sep) over security-definer SQL in 0021: cap 2 free / 4 Plus (the joiner's own Plus counts), one group per user, `for update` on both groups in id order for the last seat, `cwg.membership` transaction flag lets the items guard step aside for moves; bulk writes are plain SQL so no pushes fire. Invites: `group_invites` (6 chars, no 0/O/1/I, 7 days, multi-use, revocable); groups auto-name ("Can's saves" / "Can & Joyce" / "Can, Joyce & Sam") until renamed; avatar colours from a fixed palette, first unused in the group; every new auth user is provisioned a personal group + profile + digest schedule by trigger
- [x] Pushes carry threadIdentifier per group — `notify-save` and `send-reminders` both pass the group id as `thread-id`
- [x] Tests for `group-membership`: `supabase/tests/membership_battery.py` (79 checks on staging, incl. a two-thread last-seat race and the HTTP path) + Deno unit tests for the code helpers. Rollback script `0021_membership_down.sql` rehearsed down → up
- [x] Per-event Remind (`0024_item_reminders.sql`): `items.reminder_offset_days` / `reminder_anchor` / `remind_at`, `reminder_runs` send-state, `send-reminders` + `dispatch_reminders` at 10:00 home time. Weekly digest push, `digest_schedules` / `digest_runs`, and local last-chance notifications removed. Shortcut `digest` pull kept.
- [x] In-app account deletion with export-before-delete — build 77 (`delete-account`: tombstones the profile, dissolves a last-member group, revokes the Apple token; `SIWA_*` secrets set)

### Phase 3
- [x] 4-active-items-per-category cap (active = saved and not ended): DB trigger on transitions to active (insert or putBack), ignoring routine upserts, bypassed by the membership function; paywall sheet; "n / 4" chips — `0030_plus_cap.sql` (applied; uncategorised saves never count), `CategoryCap` mirror, `PlusPaywall`, "3/4" on chips from 3 up
- [x] Unprompted upgrade: Plus section in Settings under My group (status, Manage, Restore); "Invite people" on a full free group opens the same paywall
- [x] Parse-then-paywall ordering (capture and put-back; saves itself once Plus lands); share extension parks capped saves in the inbox, the app asks once and imports them when there's room
- [x] CanWeGo Plus via StoreKit 2 + `record-entitlement` function writing per-user rows (no webhook); `group_is_plus`; Restore/Manage; `displayPrice` — `PlusStore` (appAccountToken = user id, finish only once recorded, daily re-post), `SubscriptionStoreView`, `ios/Plus.storekit` for local runs. `ASC_*` secrets set. **Still needed:** attach the two products to the version you submit, and a sandbox purchase on TestFlight
- [x] Nightly entitlement re-verification cron against the App Store Server API (`verify-entitlements` + `0031_plus_jobs.sql`, applied)
- [x] ~~Per-user daily AI quota (10 free / 50 Plus)~~ — replaced 4 Oct by a limit people can understand: **10 new saves a day per person free, 50 with Plus** (`0043_daily_adds.sql`: counted from home midnight, a delete frees the slot, server-enforced and mirrored by `DailyCap`; "That's ten for today" paywall, "Busy day!" at fifty, share-sheet and Siri saves over it land the next morning). Lookups keep a hidden ceiling of 20 / 100 a day in `_shared/quota.ts`, and from the fifth vague search of the day a quick check turns searches away ("We save, we don't search") without spending one

### Phase 4
- [x] Legal pages — support, privacy and terms, on `wegocan.com` since 20 Nov (GitHub Pages and `docs/` retired)
- [ ] App Store assets (screenshots, description) and App Privacy labels
- [x] Export my data — build 77, as three files people can open anywhere rather than JSON: a spreadsheet (CSV, every field), a calendar (ICS of dated events) and a readable list (Markdown), behind a half-height sheet explaining each; also offered before account deletion
- [ ] App Review kit: free-tier demo group seeded to the cap, permanent invite code, nightly reset; review notes carry the code only — never an account password
- [ ] Apple Small Business Program enrolment
- [x] Production APNs key check — `apns.ts` tries production first, and TestFlight phones (production environment) receive save pushes, reminders and push-started Live Activities
- [x] Google Places as the last resort — build 78, 24 Sep. Key `GOOGLE_MAPS_API_KEY` (restricted to Places API (New)). Every saved place gets Google's address and pin when the name matches; events ask only when nothing else could pin the venue; locate tries Google before web search. Photos only after the page, the official site and Wikipedia all miss, stored as a signed link to `place-photo` (fresh photo per load, so only the place ID is kept) with the credit in the link and on the detail page; the phone's thumbnail refresh still replaces a Google photo with the page's own. Existing blank places backfilled (`scripts/backfill-place-photos.ts`: 2 of 2). Still to do by hand: daily quota caps and a budget alert on the key
- [ ] External TestFlight beta, then launch

### Phase 5
- [x] ~~5.1 Configurable widget~~ — dropped; widget as build 78 plus a next button on medium and large. Revisited 25 Nov (build 150): Show and category settings in Edit Widget
- [x] 5.2 Siri and Spotlight know your saves (24 Sep, after build 78). `SaveEntity` (IndexedEntity) linked to each existing Spotlight result (`associateAppEntity`, results themselves unchanged) so it reaches the semantic index; `SaveQuery` searches title / venue / area / category / who saved it. Intents: Open Save (the reminder-tap route), What's On (today / this weekend / this week / closing soon, on the home calendar and the Events page's 21-day window), What's Closing Soon, Save a Link (parse, then the share extension's inbox, so duplicate and category checks apply). App Shortcuts phrases for all four. The detail sheet carries `.appEntityIdentifier` for on-screen "this". All iOS 18.4+ API, so iOS 26 gets it too. `CanWeGoIntentTests` (UI-test target, own scheme, not in the archive): 8 `AppIntentsTesting` tests against the installed app, all passing. Left out: mark been (widget button was dropped; ask before adding it to Siri) and remind me
- [x] 5.2b Add by voice (24 Sep, build 81). "Add something to Can We Go" → Siri asks what → a description ("the latest Anish Kapoor show at the Hayward") goes through the parser (6–40 s), an exact duplicate is answered with who saved it, a near-match is named in the question, and the read-back ("… at Hayward Gallery, on until 18 October"; "… which ended on 2 April 2024") is confirmed before it's parked in the inbox like a shared link. Also: Siri knows the app as "Can We Go" and "CanWeGo" (the display name's question mark hid it), more phrasings and period synonyms
- [x] 5.2c One-sentence adds on iOS 27 (24 Sep, build 82). Adopts the Reminders schema's `createReminder` only (`AddSaveByVoiceIntent`): Events and Places are the lists, a save is the item (dates, been as completed, summary as note, category as tag); Siri fills the title from the sentence, so "Add the latest Anish Kapoor exhibition at Hayward Gallery to Can We Go" runs the same lookup, duplicate check, read-back and inbox as 5.2b. The schema's other fields (flag, recurrence, location trigger, section) are accepted and ignored. iOS 26 keeps the two-step version. Not adopted: update/delete (mark been by voice), `system.searchInApp`
- [ ] 5.2 follow-ups: Remind Me intent; try the phrases, the two-step add and the one-sentence add with real Siri on a device
- [x] 5.3 Visual Intelligence (24 Sep). `VisualSaveQuery` (IntentValueQuery on `SemanticContentDescriptor`) reads the frame's text on the device (Vision), matches it against save titles and venues (whole title, or most of its telling words; venue on the image lifts it; done and missed sink), and returns up to five saves with their widget photo, then **Save to Can We Go**, which opens the composer on the picture and parses it like a shared screenshot. "More results" (`semanticContentSearch`, opens the app) runs the Events or Places search on the best match, or the composer when nothing matches. Frames are kept in Caches for a day. The Visual Intelligence module is device-only, so that part sits behind `canImport` and was checked with a Release device build and its intent metadata; reading, matching and all three hand-offs were checked on the simulator with rendered posters (`CWG_VISUAL` hook). Still to try: the real camera and screenshot flow on a device
- [ ] 5.3 follow-up: try Visual Intelligence with a real poster and a screenshot on a device
- [x] 5.4 On-device instant draft for screenshots and text; offline drafts parse later (build 83: "First look" card while the parser works, ~2–5 s on the simulator; every field checked against the written text; offline: "Save draft" goes into the library and gets the parser's card on reconnect, or "Save for later" without Apple Intelligence goes through the inbox. Follow-up: on the phone, save a draft in Airplane Mode and check it fills in when back online)
- [ ] 5.5 Plan our day on Private Cloud Compute, with an Evaluations suite; decide free vs Plus
- [x] 5.6 Live Activity on the day, push-started and ended by `send-reminders` (build 83; migrations 0032–0033 and send-reminders deployed 24 Sep). Only on the day itself: "morning of" reminders and hand-picked ones, starting the moment the reminder goes off and running up to 8 hours (the system cap), gone by midnight home time; the earlier reminders stay notifications. Every group member; the reminder push is unchanged (Apple requires an alert on a push start, so it is silent). Looks like the list cards: theme colour, display face, the photo melting in from the right, a thumbnail in the Dynamic Island. No buttons, a tap opens the save. Settings → Reminders → "The day on your Lock Screen" (named "Live Activity on the day" until build 154), on by default, per iPhone; iOS's own switch is respected too. No landscape API in the iOS 27 SDK (the system lays it out); `.small` added for Apple Watch / CarPlay. Follow-up: on the phone, check the Lock Screen and Dynamic Island on the next day-of reminder
- [ ] 5.7 Localisation: String Catalog, six languages reviewed by native speakers, summaries in the saver's language, localised listing
- [ ] Featuring Nomination filed in App Store Connect once 5.2–5.3 are in TestFlight

## Since build 83

Builds 84–154, 25 Sep to 30 Nov 2026. Commit messages carry the detail; this
is the shape of it.

- **Reading saves (builds 84–105, 129).** The parser takes typed saves,
  JSON-LD dates, nights past midnight and screenings a page keeps in its
  scripts; showings sync to the group (0044) and become one-tap chips in the
  plan sheet. Pages that wall off the server (Cloudflare) are read by the
  phone instead. Geocoding moved to Photon and postcodes.io. A test set
  (`scripts/parse-eval`) and `supabase/tests/parse_gate.ts` guard prompt
  changes; page reads run on Sonnet.
- **Plans and the day itself (builds 95–132).** Pick a day to go, with a
  bell for the reminder; a one-month calendar with showing dots; the
  morning-after check-in; live opening hours from Google; Lock Screen and
  Live Activity on the day, never doubled with the reminder push.
- **Siri and the system (builds 96–105).** Ask your saves with Apple
  Intelligence; Siri lists, calendar and one-sentence adds on iOS 27; Lock
  Screen Up Next and On Now widgets; a Control Center add button.
- **Limits and Plus (build 97 onwards).** 10 new saves a day free, 50 with
  Plus (0043), counted from home midnight; a hidden lookup ceiling; the
  paywall reworked; renewal state in Settings.
- **City picks (builds 127–140).** "Trending in <home city>" from the
  city's guides (Time Out, The Infatuation…), stored whole so a tap opens a
  ready card without a lookup; `warm-cities` keeps the pools fresh by demand.
- **Onboarding and Settings (builds 120–136, 141; reworked in 154).** The
  build 120–141 versions (one together question, "Here's the idea" with a
  looping card strip, a closing page; Settings as one page with three doors)
  were replaced in build 154, below.
- **Sharing and wegocan.com (builds 129–130).** A save travels as a
  wegocan.com link that opens it ready to save; universal links for invites
  and saves; the site (landing, invite and save pages, legal pages) on
  Cloudflare Pages.
- **iPhone Duo (builds 143–145, 148–149).** List and save side by side when
  open, bars down the side, onboarding as one column, actions clear of the
  outer display's camera.
- **The November audit (builds 146–149, 19–24 Nov).** Eleven groups from a
  full audit, tracked on the audit canvas:
  - cost holes closed (atomic quotas, run ledgers, timeouts, 12k-character cap);
  - never lose a save (inbox, sign-out, deletion and swap paths);
  - privacy policy and deletion copy say exactly what happens; no member
    emails on the server, server-stamped rows, a nightly purge (0053–0054);
  - site hardening (CSP, HSTS, capped invite lookups);
  - readability at 4.5:1 in every theme;
  - activation: the second-save nudge and the "Did you go?" pass;
  - server robustness: `job_runs` for every cron job and a daily alert push
    (`job-health`), capped page reads, MetricKit reports (0055);
  - sync v2: column-level merge, changed-only pushes, incremental pulls on
    `touched_at` (0056), a versioned store set aside only when damaged;
  - release hygiene: version 1.0, `release.sh`, `deploy-functions.sh`,
    `deno.lock`.

  Closed by choice rather than built: the in-app AI consent ask (A1; the
  privacy policy names the provider instead, review risk accepted), the
  "send to your partner" prompt after a save (P3), and longer invite codes
  (S4; they stay six characters behind a site-wide breaker on wrong
  guesses). Group 11, featuring, is still open: see below.
- **Capture and themes (builds 150–153, 25–26 Nov).** The capture drawer
  develops the photo, settles the words in and drops the pin, and its
  status capsule becomes Save; the composer is one bar of interactive glass
  with + inside, and its suggestions type out. Themes: lighter paper cards
  and accents for the light themes, three new ones (Graphite, Plum, Chalk;
  14 in all, each with its own home-screen icon; Forest Green renamed
  Olive). A Light and Dark theme pair was tried and removed. Configurable
  home-screen widget (Show and category). Job alerts no longer push for a
  failure the job has recovered from.
- **Build 154 (30 Nov): onboarding, settings, Did you go?.**
  - Onboarding before sign-in is three animated pages showing what the app
    does (save from anywhere, sorted by when, together), with Skip; then
    plainer questions ("Who's it for?", "Where do you go out?", "What do
    you want to go to first?"). The share-sheet tip follows the first save.
  - Settings opens on your list as a pass (who's on it, the city, saved /
    been to / since, an Invite stub), then quiet rows on a soft panel:
    Reminders, Add plans to, Directions in, The look (every theme as a
    miniature), Plus, Account. The list page shows each person's join date,
    a dashed invite card, the city and join/leave; Plus, when on, is a
    receipt.
  - The app says **list** everywhere it used to say library or group.
  - "Did you go?" gets a melting photo, pull feedback and a closing summary;
    light themes keep the card photo sharp under one wash; the map's
    not-open-yet pill reads Show / Hide.

## Still before launch

- App Store assets (screenshots, description) and App Privacy labels
- App Review kit: demo group at the cap, permanent invite code, nightly reset
- Featuring work (audit group 11, not started apart from the widget):
  layered Liquid Glass icon with dark and tinted variants for all 14
  themes (A4), iPad layout and a String Catalog with 3–4 languages (A6),
  App Clip for invites and the on-device draft before the server parse
  (F1; the configurable widget part is done), Accessibility Nutrition
  Labels and the nomination (F2)
- On a device: Siri phrases, Visual Intelligence with a real poster, a
  day-of Live Activity, an offline draft, and two phones editing one save
- Google Places key: daily quota caps and a budget alert
- Apple Small Business Program; external TestFlight beta; attach the Plus
  products to the submitted version

## Post-launch backlog (cut from launch, not forgotten)

Add these in response to real users, not guesses:

- ~~**Universal links + landing page**~~ — shipped on `wegocan.com` (site 26
  Oct, app build 129): landing page, invite and shared-save pages with Open
  Graph previews.
- **Google sign-in** and account linking, if anyone asks for it.
- **Tuned-city boosts**: an optional table of prompt examples and sample
  links for cities where the experience has been hand-checked — a boost on
  top of home location, never a gate.
- **Roles**: an owner who can remove a member (the ex/flatmate scenario).
- **Save-choice sheets on join/leave**: "start fresh" archives, partial
  "take my saves" moves, journal copy-vs-move rules.
- **App Store Server Notifications webhook** — only if on-device
  entitlement reporting proves too slow to propagate across members.
- **Item history table** (who changed what, when) and restore-a-version.
- **30-day Recently Deleted bin** in Settings with a server purge cron.
- **Maintenance mode** and feature flags in `app_config`.
- **Family Sharing** on Plus.
- **Ask for a review** after the third "We did go".
- **Rate-limit invite-code attempts** if codes ever see brute-force traffic.
