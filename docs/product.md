# CLO product

## Vision

Open your closet. Know what to wear. CLO turns the clothes you already own into a calm, quick morning decision.

## Target user (proposed)

Filipino college students who:

- deal with heat and sudden rain,
- commute (jeepney, train, walking),
- follow campus dress codes on some days.

Not validated. Run interviews before building for this group alone.

## Core loop

1. **Add** clothes once: one photo of a few pieces, split, backgrounds removed, tagged (category, colour, warmth).
2. **Open** CLO in the morning: Today shows an outfit on the wardrobe rail with a short reason ("Rain later. Closed shoes may help.").
3. **Adjust**: swipe a row to change a piece, or keep one and shuffle the rest.
4. **Wear** it (with Undo) or save the look.
5. CLO rotates what you skip, matches colours and never repeats a pair you turned down.
6. Tomorrow's outfit arrives before you open CLO: a reminder or the widget.

## Screens

| Screen | Purpose |
|---|---|
| Welcome | One-line promise, then starter pieces, campus week and weather. |
| Today | The day and weather, a one-line headline that says why this outfit, a swipeable rack, dress / jacket / bag strip, Keep / Shuffle / Wear / Save, Skip a pair, week planner. |
| Closet | Pieces by category, or not worn lately, plus saved Looks. |
| Add (a sheet from the +) | Camera or photos, several pieces per photo, background removal, editable tags. |
| Community | Feed of shared looks. Like, share, report. |
| You | Who you are, one next step, the last outfits worn, past months. |
| Settings (from You) | Morning outfit, campus week, weather, backup, account and privacy, plan. |

Navigation: bottom tab bar (Today, Closet, Community, You) with a + in the middle. See `docs/decisions.md` 2027-01-01.

## Hypotheses to test

- **First outfit fast**: users who get an outfit in their first session return. Test sample closet vs "add your own 3".
- **Keep my jeans**: keeping one piece and shuffling the rest drives repeat use.
- **Messaging**: A "Decide what to wear in a minute." vs B "Get more outfits from what you own."
- **Weather trust**: the smallest weather hint students act on.

## Roadmap (priority order)

1. Effortless first outfit (onboarding).
2. Fast clothing capture: photo, background removal, auto tags with easy correction.
3. Context: weather, commute, campus dress-code days.
4. A reason to come back each morning.

Can wait: social sharing, shopping, cross-device sync, outfit calendar.

## Open questions

- Sample-first or own-three onboarding?
- Which campus-rule inputs are needed, and how are they entered?
- How long should a kept piece stay kept?
- Manual weather fallback when offline or location is off?
- Privacy: where photos live, and how deletion works.
- Rights to the garment cutouts that remain in `prototypes/`.

## Website

The landing page in `website/` opens with a photographic CLO wordmark that unfolds into three looks as you scroll. The sample closet is a light oak aparador: swipe tops, bottoms and shoes, keep a piece, shuffle the rest or start from a plan. A wall shows all 27 outfits from the nine pieces, and any of them opens in the closet. Four steps show the iPhone app, a sample week covers weather and campus rules, then come pricing and an FAQ. Visitors can save outfits in this browser and pack from one shared checklist. The campaign and clothing images are AI-generated. The iPhone app is in development.

## Prototype status (2026-12-19)

- `prototypes/website-lookbook-v2-2026-12-19.html` lets visitors shuffle directly among three portraits. Private website concept.
- `prototypes/website-lookbook-2026-12-19.html` pairs three AI-generated portraits with a working outfit shuffle. Private website concept.
- `prototypes/website-moodboard-v2-2026-12-19.html` explores a landing page with an interactive shuffle and references from Mobbin and One Page Love. Private concept only.

- `prototypes/wardrobe-prototype-2026-12-16.html`: all screens above plus a Product vision view. 28 Chromium checks pass, offline. Weather and outfit logic are simulated. Safari and real phones untested.
- `prototypes/mobile-prototype-2026-12-16.html`: phone-first redesign (current). Welcome, Today with Shuffle/Wear above bottom tabs, keep/swap sheets, closet shelves, camera/library Add, Saved; Product vision moved to settings. 104 Chromium + WebKit checks pass at 360–430 px widths, offline. Real camera, notched devices and real weather still untested.

## App status (2026-12-26)

- `app/`: SwiftUI iOS app, 5 tabs.
  - Onboarding: pick starter pieces, campus week, weather permission with Manila fallback. Sign in to restore.
  - Today: swipeable tops and bottoms or dresses, and shoes, a jacket and bag strip, colour matching, Skip a pair, Keep per row, shuffle and swipe with undo, save, wear with undo (kept in a wear diary for the coming monthly recap), live weather and 7-day forecast, dress-code line, uniform days, week planner sheet, which also logs the last 2 days.
  - Closet: Pieces (lit shelves, a named grid per category, edit, "OK for campus", looks that use a piece, progress card under 9 pieces, a "Not worn lately" filter) and Looks (planned or worn status, share as image, plan for a day, post).
  - Add: a sheet from the + in the tab bar. Camera or up to 20 photos, each split into its pieces ("Use as one piece" undoes it), reviewed on one list with Retry, category check and "Add all". On-device background removal and tag guesses. Unfinished photos wait in Closet, and new pieces light up there.
  - Community: feed, like (no counts), share, report, block, delete own post, composer from a saved look. Works, with rules, a word filter, first posts and reports checked in the app, and a blocked list. Switched off for the public.
  - Monthly recap: a picture of the month's outfits to share, with outfits to leave out and a Night or Day look. On You, and on Today when a month ends.
  - Morning outfit: daily local reminder with a picture and a "Wearing it" button, Home Screen (small, medium) and Lock Screen widgets, seven days ahead.
  - You: name and picture, one next step, the last three outfits, past months. Settings holds the morning outfit, campus week, weather, premium, backup and restore. Username, delete account and stored data are in Privacy and data.
- 75 unit tests pass. Walked through in the iPhone 17 Pro Simulator.
- "AI" means Apple's on-device Vision only: background removal, splitting a photo into pieces, a clothing-type guess and a colour name. Outfit picks are rules (weather, dress code, rotation, colour, pairs you skipped or saved), not learning.
- Accounts and closet backup run on Neon: emailed codes, backup when CLO closes, restore on a new phone.
- Not done: Community for the public, our own email sender; real-device check of background removal; App Store Connect products for real purchases; moderation review tool for reported posts.

## Android status (2026-12-27)

- `android/`: the iOS app in Jetpack Compose, 4 tabs (Today, Closet, Community, You) and the +, Android 9 and newer. Offline, and everything stays on the phone.
- Same outfit rules, planner, looks, campus week, weather, 30-piece limit, 6:30 AM reminder and home screen widget as iOS. 62 JVM tests pass: the iOS cases, plus a full phone and CLO closed halfway.
- Splitting: all 16 pieces found in four AI-made test photos, 15 with the right kind. A denim jacket read as a top. Sandals are found but marked as closed shoes.
- Checked on an Android 15 emulator at 412 × 915 and 360 × 640, with text at 1.5 times, and with animations off.
- Not done: a real phone, TalkBack by ear, Community, sign-in, backup, Premium, a Lock Screen widget and a store build.

## Design kit status (2026-12-19)

- `kit/`: tokens in `tokens.json` generate Swift, Kotlin and CSS. `kit/index.html` shows every token and component, with a working Today screen.
- `android/`: Compose port of the kit, now used by the Android app.
- `make verify` passes: token check, 12 iOS unit tests, Android build.
