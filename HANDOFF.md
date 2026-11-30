# Handoff: Can We Go?

For the next AI assistant picking up this project. Read this first, then
`README.md`, `ios/README.md` and `LAUNCH_PLAN.md`. Written 29 Nov 2026;
updated 30 Nov after Build 154 (`87448c8`, tag `build-154`).

## 1. What the project is

Can We Go? is a native iOS app (SwiftUI + SwiftData, iOS 26 target with iOS 27
features behind `#available`) for saving events and places with your partner
or friends: a shared **list** for up to 4 people (2 free, 4 with Plus). You
save links, screenshots or a sentence; a Supabase edge function (`parse`,
Claude) reads them into cards with dates, venue and photo. The founders are
Can (the owner, the person you're working with) and Joyce. Backend is Supabase
(Postgres with group-scoped RLS, edge functions in Deno, cron). The website
`wegocan.com` is in `site/` on Cloudflare Pages.

- Version 1.0. **Build 154** (30 Nov) was archived and opened in the
  Organizer for Can to upload; TestFlight had Build 153 before it. Build 154
  carries everything in section 4.
- Not launched yet. What's left before launch is in section 6.

## 2. How Can likes to work (follow these)

### Process
- **Visual work starts with mockups.** For any visual or copy change of size,
  show 2–4 options to choose from before building (previously as Cursor
  canvases, see section 7). Small tweaks he asks for directly can just be done.
- Work in **slices**: build → screenshot on the simulator in at least one dark
  and one light theme → run tests → commit → push to `main`. Show him the
  screenshots.
- Commit messages: one plain sentence in the area's voice, e.g.
  `Settings: rows sit on a soft panel again`. Body only if needed.
- Builds for TestFlight: `ios/scripts/release.sh` (bumps the build number in
  every target, commits `Build N`, tags `build-N`, pushes, archives, opens
  the Organizer). **Can uploads from the Organizer himself.**
- Be conscious of AI/API credits (parser runs, model calls, image generation).
  Only generate images when he explicitly asks.

### Copy and design
- Copy must sound human and plain, never "AI generated", generic or
  mouthful-y. Short sentences, British spelling, curly apostrophes
  (`\u{2019}` in Swift strings). He has repeatedly pushed back on generic copy.
- **Naming:** it's a **"list"** everywhere (never "library" or "group" in UI
  copy; code still says `group`/`GroupCard`). The people are "you and Joyce"
  (sample partner name).
- Design references: the best iOS apps; simplicity, subtlety, nothing that
  looks like generic or "vibe coded" UI. Liquid Glass where iOS uses it.
- Google Places photos are **always the last resort** for thumbnails, never
  first. City recommendations should never show without a thumbnail.

### Hard rules (safety)
- Don't read `.supabase.env` without asking. Keys live only in
  `scripts/parse-eval/data/keys.env`. Never read `.p8` contents.
- **Production database writes need Can's explicit approval.** Direct queries
  are read-only. Schema changes that touch security, drop things or add
  `NOT NULL` are rehearsed on a throwaway staging copy first
  (`supabase/tests/README.md`).
- **Deploys need approval** (edge functions via `scripts/deploy-functions.sh`,
  site via Wrangler, `supabase db push`).
- Pushing to `main` is normal here but goes through his approval in the tool.
- Simulators: don't modify the simulator store or erase simulators. The
  **iPhone Duo simulator `C9F8B1A4-BF11-4C72-B246-66C834930D41` is his; don't
  touch it.** Creating and deleting your own throwaway simulator is fine.
  When you finish screenshotting, relaunch the app plainly (no env hooks),
  because he uses the same simulator.
- Don't sign the simulator into his real account (plant a session) without
  asking.
- Worktrees: copy `ios/CanWeGo/Resources/Secrets.plist` and `seed-items.json`
  in without reading them.
- No real account credentials in App Store Connect, ever (an incident in
  September: Apple's automated runs edited real saves).
- Remove any temporary `CWG_TMP_*` debug hooks before committing. Keep the
  "Replay onboarding" row in Settings for now (marked temporary in code, but
  he wants it until release).

## 3. Build, run and test

Run from `ios/`:

```sh
# Build for the iPhone 18 Pro simulator
xcodebuild -project CanWeGo.xcodeproj -scheme CanWeGo \
  -destination 'platform=iOS Simulator,id=14678E3D-95A7-4347-B3B0-E0E4400645DE' \
  -derivedDataPath /tmp/cwg-dd build -quiet 2>&1 | rg "error:" -A3

S=14678E3D-95A7-4347-B3B0-E0E4400645DE   # iPhone 18 Pro, fine to use
xcrun simctl install $S /tmp/cwg-dd/Build/Products/Debug-iphonesimulator/CanWeGo.app
SIMCTL_CHILD_CWG_SETTINGS=1 SIMCTL_CHILD_CWG_THEME=midnight xcrun simctl launch $S com.cansaglam.CanWeGo
sleep 14; xcrun simctl io $S screenshot /tmp/shot-1.png   # first launch after install needs longer
```

- Tests: `swift test --package-path ios` (15 sync-merge tests),
  `deno test --allow-env --allow-read supabase/functions/_shared/` (backend),
  and the `CanWeGoIntentTests` Xcode scheme (11 App Intents tests against the
  installed app; not run recently).
- The Xcode project uses file-system synchronized groups. The share extension
  target compiles the whole `CanWeGo` folder except files listed in
  `membershipExceptions` in `project.pbxproj`; app-only code uses
  `#if !APP_EXTENSION`.
- `ios/scripts/screenshots.sh` photographs every screen the hooks reach.

### Launch hooks (env vars, pass as `SIMCTL_CHILD_<name>`)
- `CWG_NO_PROMPTS=1` (no tips/prompts), `CWG_THEME=<theme>` (midnight, ink,
  graphite, petrol, forest, wine, plum, cobalt, moss, terracotta, oat, stone,
  blush, chalk; the last four are light), `CWG_SKIP_AUTH=1` (local demo data).
- Settings: `CWG_SETTINGS=1|paywall|export|city`,
  `CWG_SETTINGS_PAGE=group|reminders|look|plus|account`,
  `CWG_GROUP_MEMBERS=Can,Joyce`, `CWG_PLUS=free|mine`.
- Onboarding preview: `CWG_ONBOARDING_PREVIEW=1` with
  `CWG_ONBOARDING_PAGE=anywhere|when|welcome|together|name|home|save|joined|notify`,
  plus `CWG_ONBOARDING_CODE`, `CWG_ONBOARDING_TOGETHER`,
  `CWG_ONBOARDING_PICKS`.
- Others exist (grep `environment["CWG_`): `CWG_TAB`, `CWG_JOIN`,
  `CWG_INVITE`, `CWG_PAYWALL`, `CWG_CAPTURE`, `CWG_DETENT`, `CWG_EMPTY`,
  `CWG_OFFLINE`, `CWG_VISUAL`, `CWG_FORCE_UPDATE`, …

## 4. What was just done (in Build 154)

Since Build 153 (`92113bf`), newest last:

- **Did you go? sheet** (`d619424`, `5814c6a`, `b5a8a75`): melting photo,
  pull feedback, closing summary in plain words.
- **Light themes** (`8be460a`): the cards' photo sharp under one eased wash.
  The Light/Dark theme pair was removed (`1367fdb`); 14 themes remain.
- **Map** (`6c6a120`): the not-open-yet pill reads "Show …" / "Hide …".
- **Onboarding rework, direction B "Three beats, then you"**
  (`789189f`, `e240d23`):
  - Before sign-in, three animated pages show what the app does
    (`Views/Onboarding/OnboardingBeats.swift`, `BeatDemo`): save from
    anywhere (links become cards), sorted by when (closing soon rises), and
    together (faces appear, a new save arrives). A glass "Skip" jumps to the
    welcome/sign-in page. Reduce Motion shows end states.
  - Pages: `anywhere, when, welcome, together, home, name, save, joined,
    invite, notify`. The old intro and done pages were removed.
  - Plainer questions: "Who's it for?" (Just me / Me and others, with "Got
    an invite? Enter the link or code"), "Where do you go out?", "What do you
    want to go to first?".
  - `ShareTip` now shows after the first save.
- **Settings rework, direction A "The pass"** (`1bfdde4`, `a679358`,
  `7403e50`):
  - New `Views/SettingsPass.swift`: `ListPass` (your list as a ticket: logo,
    "Can & Joyce" or "Your list", city, saved / been to / since stats, a stub
    with faces and an Invite button), `TicketShape`, and `ThemeGrid` (every
    theme as a miniature of the list).
  - Main page: the pass, then icon rows (Reminders, Add plans to, Directions
    in, The look), then Plus and Account, then Replay onboarding, then a
    small footer (logo, Privacy · Terms, version; long-press the version for
    the onboarding preview). The about paragraphs were dropped.
  - New pages: **Reminders** (notifications + "The day on your Lock Screen"
    Live Activity toggle) and **The look** (theme grid; "The app icon changes
    with it.").
  - **Your list** page: compact pass (tap to change the city), members with
    "Since <month year>", a dashed "Bring someone in" card, "We go out in",
    "Join another list", "Leave this list".
  - **Plus** page: when Plus is on, a receipt-style card ("On for you both",
    who pays, the three perks); the Free vs Plus comparison only on Free.
  - "List" wording through settings, invite/leave flows, account and paywall.
  - Rows sit on a soft panel: `SettingsView.rowBackground =
    AppBackground.wash(0.07)`; the pass, invite card and receipt sit on the
    sheet without one.
  - `GroupHeader` was deleted; `ThemeSwatchRow` is still used by onboarding.

### Not yet verified
- A real first run from a fresh install (Skip button, sign-in), Reduce
  Motion on the onboarding beats, iPhone SE and Duo sizes.
- Settings: signed-out state, the Plus page on Free, large Dynamic Type, SE.
- `CanWeGoIntentTests` after these changes.

## 5. Immediate next steps (suggested order)

1. Check the unverified items above and fix anything found.
2. Confirm Can uploaded **Build 154** (already archived) and test it on a
   device.
3. Add builds 150–154 (capture drawer, composer, themes, Did you go?,
   onboarding B, settings A) to "Since build 83" in `LAUNCH_PLAN.md`.
4. Then **audit group 11, Featuring** (section 6).

## 6. The audit plan and what's left

A full audit on 19 Nov 2026 (build 145) found 41 issues plus product ideas,
grouped into 11 fix groups. **Groups 1–10 are done** (details in
`LAUNCH_PLAN.md`, "The November audit"):

| # | Group | Status |
|---|---|---|
| 1 | Lock in and close the cost holes (E1, S1, S2, S3, S7, S8) | Done |
| 2 | Never lose a save (D2, D3, D4, D7, D8, D9) | Done, build 146 |
| 3 | AI disclosure and account copy (A1, A8, A7) | Done; in-app AI consent ask declined for now (review risk accepted) |
| 4 | Database tightening (S5, S11, A7, O1–O3) | Done, migrations 0053–0054 |
| 5 | Site, invites and share pages (A3, S4, S6, S13, O4) | Done |
| 6 | Readability and polish (A2, A5, A9) | Done, build 147 |
| 7 | Activation (second-save nudge, Did you go?; send prompt dropped) | Done, build 148 |
| 8 | Server robustness and alerts (S9, S10, S12, E3) | Done, migration 0055 |
| 9 | Sync v2 (E2, D1, D5, D6, D10) | Done, migration 0056, build 149 |
| 10 | Engineering hygiene (E4, E5, E6) | Done |
| 11 | **Featuring** | **Next, not started** |

### Group 11: Featuring (the things App Store editors look for)
- **A4, layered icon.** App icons are flat PNGs (`ios/CanWeGo/Assets.xcassets/
  AppIcon*.appiconset`, one per theme, 14 sets, switched with the theme). Rebuild
  the "GO?" mark as a glyph layer in Icon Composer with dark and tinted
  variants, and derive every theme's icon from it.
- **A6, iPad and languages.** The app is iPhone-only. The Duo side-by-side
  layout is most of an iPad layout. Add a String Catalog with
  `String(localized:)`, replace hand-rolled plurals and the forced en_GB
  locale, then 3–4 languages (the launch plan's 5.7 lists French, German,
  Spanish, Italian, Portuguese, Japanese, each read by a native speaker).
- **F1.**
  - Configurable widget: partly done in `514d5df`, where Edit Widget offers
    Show (everything / events / places / planned) and a category.
    An older shelved attempt is in `git stash@{0}` ("Phase 5.1 widget
    filters (shelved)"); check before reusing it.
  - An **App Clip for invites**: see the shared save or list and join
    without installing.
  - **On-device draft first**: run the Foundation Models draft before the
    server parse.
- **F2.** Accessibility Nutrition Labels in App Store Connect, then the
  **Featuring Nomination** (pitch Visual Intelligence, App Intents, the
  Live Activity and the Control Center control).
- Before building group 11, show mockups: icon layers, the iPad layout, the
  widget configurations.

### Still before launch (from `LAUNCH_PLAN.md`)
- App Store assets (screenshots, description) and App Privacy labels.
- App Review kit: a free-tier demo list seeded to the category cap, a
  permanent invite code, a nightly reset; review notes carry only the code.
- On a device: Siri phrases, Visual Intelligence with a real poster, a
  day-of Live Activity, an offline draft, two phones editing one save.
- Google Places key: daily quota caps and a budget alert.
- Apple Small Business Program; external TestFlight beta; attach the two
  Plus products to the submitted version and do a sandbox purchase.
- Open launch-plan items: 5.2 Remind Me intent; 5.5 "Plan our day" on Private
  Cloud Compute (free or Plus is undecided); 5.7 localisation.
- Post-launch backlog is at the end of `LAUNCH_PLAN.md`.

## 7. Where things live

- `ios/CanWeGo/Views/`
  - `SettingsView.swift` (main page and sub-pages), `SettingsPass.swift`,
    `GroupSection.swift` (list page, invite sheet, `GroupUI`),
    `ThemeSwatchRow.swift`.
  - `Plus/PlusPage.swift`, `Plus/PlusPaywall.swift`.
  - `Onboarding/` (one file per page, plus `OnboardingBeats.swift`).
  - `AppBackground.swift` holds the theme system: `AppTheme` and the
    `AppBackground.ink/base/accent/sheet/secondaryInk/wash(_)` colours.
- `ios/CanWeGo/Support/`: sync (`SupabaseSync.swift`), `GroupStore.swift`
  (`GroupCard`), stores, widget snapshot.
- `ios/CanWeGo/SyncCore/`: the pure merge rules under `swift test`.
- `supabase/functions/`: edge functions (`_shared/` has the shared code and
  Deno tests). `supabase/migrations/` (latest `0056`), with
  `supabase/rollback/` and the rehearsal runbook in `supabase/tests/`.
- `site/`: wegocan.com.
- Design history: Cursor canvases in
  `~/.cursor/projects/Users-cansaglam-Desktop-for-science-and-pleasure/canvases/`.
  These are React `.canvas.tsx` files you can read as source. The useful ones:
  - `full-app-audit-nov-2026.canvas.tsx`: all 41 findings with file
    locations.
  - `audit-fix-plan.canvas.tsx`: the 11 groups.
  - `onboarding-directions.canvas.tsx` and `settings-directions.canvas.tsx`:
    the chosen B and A directions.
- Older plans: `~/.cursor/plans/*.plan.md`.
