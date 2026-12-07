# Google Places: daily caps and a budget alert

The server's Google key (`GOOGLE_MAPS_API_KEY` in the Supabase secrets) calls
three Places API (New) endpoints. Nothing stops a bug, a scraper or a busy day
from running them up, so cap them before launch.

| Endpoint | Called from | When |
|---|---|---|
| Text Search (`places:searchText`, with photos and types) | `_shared/places.ts` | A save's place or venue is looked up: once or twice per save, plus city suggestions being dressed |
| Place Details (`places/{id}`, opening hours) | `_shared/hours.ts`, `place-hours` | A place's drawer shows its hours |
| Place Photos (`{photo}/media`) | `_shared/places.ts`, `place-photo` | A card needs a picture (cached in `place_photo_cache`) |

Today's volume is small: about 40 saves a month (parse_runs, 30 days to
7 Dec 2026).

## 1. Restrict the key (5 minutes)

Google Cloud console → **APIs & Services → Credentials** → the server key:

- **API restrictions:** restrict the key to **Places API (New)** only.
- **Application restrictions:** leave as none. Supabase's edge functions have
  no fixed IP address to allow.

## 2. Daily caps

**APIs & Services → Places API (New) → Quotas & system limits.** Find the
per-day request limits for Text Search, Place Details and Place Photos, and
edit each one:

| Limit | Suggested cap a day | Why |
|---|---|---|
| Text Search | 500 | About 10× a busy day of saves and suggestions |
| Place Details | 1,000 | One per drawer opened on a place; cheap to leave room |
| Place Photos | 1,000 | Photos are cached after the first fetch |

When a cap is hit, the lookups fail softly: saves still save, just without
hours or a Google photo until the next day. Raise the caps at launch if real
use gets near them.

## 3. Budget alert

**Billing → Budgets & alerts → Create budget:**

- Scope: this project, all services.
- Amount: £20 a month (Places should stay inside Google's free monthly
  allowance at today's volume, so any real spend is a signal).
- Alerts at 50%, 90% and 100% of actual spend, emailed to you.

A budget only sends an email. It never stops the API. The daily caps in
step 2 are what stop it.

## 4. Check

- The next morning, Places API (New) → **Metrics** should show the day's calls
  well under the caps.
- Check Google's current free allowance on each SKU on its Places pricing page,
  and adjust the budget if it has changed.
