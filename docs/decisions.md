# Decisions

Newest first. One line each, with the date.

- 2026-12-31 CLO signs people in with Neon's managed sign-in, called straight from the app. It worked from a phone app, so the fallback in `docs/neon-plan.md` isn't needed. The session is a cookie that iOS keeps. Deleting an account is a call to our own function, because Neon has none. Backup and Community stay off until their steps.
- 2026-12-31 Android moves and can be felt: whatever is tapped sinks and springs back, tabs, pages, filters and menus slide or fade, the actions that matter give a small vibration, and clothes swing on their hangers after "Wear this". Screens take no taps while they move. All of it stops when the phone's animations are off.
- 2026-12-31 The morning reminder has a "Wearing it" button that logs its outfit without opening CLO. It logs what the reminder showed, for that reminder's day, even when tapped after midnight. On iPhone the phone has to be unlocked, because the closet can't be read after a restart until then.
- 2026-12-30 A new top or dress starts as Light and a jacket as Warm layer, not Medium. On a hot day CLO was telling people in a T-shirt to wear a lighter top. It follows the category until the person picks a warmth. Pieces already in a closet keep theirs.
- 2026-12-30 CLO keeps a wear diary on the phone: which outfit was worn on which local day, and whether it rained. "Wear this" writes it, Undo removes it, and the same outfit twice in a day counts once. "Worn today" now means this exact outfit, so taking off the jacket counts as a second one. The monthly recap (`docs/monthly-recap-plan.md`) will be built from it, starting January 2027. CLO's own sample pieces are marked so they never count.
- 2026-12-27 Android becomes the full app, ported from iOS: Today, Closet, Add, You, the morning reminder and a home screen widget. It works offline. Community, sign-in, backup and Premium stay hidden until they have a server, so the closet stops at 30 pieces (supersedes "design kit and a gallery app only", 2026-12-19). MediaPipe still does the cutouts (2026-12-22), and now also splits a photo: CLO taps what looks unlike the background and the empty areas, and keeps an answer when a second tap agrees and its edge is real. The kind comes from the outline alone, so jackets often read as tops. MediaPipe's usage reports to Google are switched off in the manifest.
- 2026-12-27 The landing page's app section shows what the app does now: several pieces from one photo, dresses and matching, the morning reminder and widget, and planning. Saved looks give up their step. The page says Android is next.
- 2026-12-26 The closet holds dresses, jackets (with hoodies and cardigans) and bags too. An outfit is a top and bottom or a dress, with shoes, and maybe a jacket and a bag. A strip under the rack on Today switches to a dress and picks the jacket and bag. Jackets are suggested only when it is cool; bags always. From an audit of Whering, Alta and Acloset, then a Codex Astra 6.3 review of the plan and the code (`docs/full-closet-plan.md`).
- 2026-12-26 CLO can send the day's outfit as a local reminder (6:30 AM by default, off until asked, once after the first "Wear this") and has Home Screen and Lock Screen widgets. Both read one seven-day snapshot, and Today opens on the outfit they promised. Uniform days stay quiet, and reminders stop after a week without opening CLO.
- 2026-12-26 One photo can hold several pieces. CLO splits them on the phone with Vision, looks again in the empty parts of the photo because Vision only returns the obvious objects, and joins shoes into pairs. The type comes from the system classifier for shoes, bags, jackets and jeans, and from the outline for the rest. It asks when unsure.
- 2026-12-26 Outfits are scored whole: weather, dress code and rotation first, then colours and saved looks. Neutrals go with everything; two unrelated bold colours lose points. "Not this combo" blocks a pair for good, and the piece's page can allow it again. Weather logic and colour rules are confirmed as rules, still to be tuned with real users.
- 2026-12-26 A day starts at local midnight. It started at 8 AM in Manila because day keys used UTC, which also gave the planner the wrong day's forecast.
- 2026-12-26 Restoring a backup is all or nothing, and a phone that hasn't finished restoring never backs up. A dropped connection could otherwise have erased the account's copy.
- 2026-12-26 Landing page motion on scroll stays small: section headings rise once and the sample week’s clothes swing once on their hangers. Nothing replays, and reduced motion turns it off.
- 2026-12-26 Friday in the sample week shows a uniform: a white blouse, navy pleated skirt and the black Mary Janes. It replaces an empty hanger with a tag. The uniform is AI-generated, with no school crest, and is not part of the nine sample pieces.
- 2026-12-26 Links on the landing page glide to their section with native CSS smooth scrolling. Keyboard focus and reduced motion stay instant. No scroll library.
- 2026-12-26 The app uses the website’s nine AI-generated sample pieces, three each of tops, bottoms and shoes. They replace the team mockup cutouts, whose rights were unconfirmed. A black skirt and black Mary Janes replace the cargo pants and black cardigan. The old cutouts remain in `prototypes/` and git history.
- 2026-12-26 The landing page ends at night: the aparador in a dark room with its door ajar, "Sleep in. Your outfit’s ready.", one button and the cream CLO wordmark. It replaces the cream link footer. The two night photos are AI-generated. FAQ answers are cards that open one at a time.
- 2026-12-26 The website is hosted on Cloudflare as static files at https://clo-closet.geraldberongoy04.workers.dev. Publish with `make deploy`. The account is pinned in `website/wrangler.jsonc`, so a different Cloudflare login fails instead of publishing elsewhere.
- 2026-12-26 Website pricing is one photo of an open walnut aparador, the 2C logo in real life, with Free, monthly and yearly to pick on the wall beside it. The closet fills with the pick: a few pieces on Free, full on monthly, packed on yearly. Premium is $5 a month or $55 a year, in US dollars. The StoreKit test file matches. A closet slider and hanging plan tags were tried and dropped as too busy. The opening headline, line and button are now one centred block above the C, L, O. The wardrobe photos are AI-generated.
- 2026-12-26 The landing page keeps the photographic C, L, O opening and the CLO footer, and gets a new middle. The sample closet is now a light oak aparador with swipeable rails, like the app. It replaces the draggable circle and the flat lay (supersedes 2026-12-20). New sections: all 27 outfits from nine pieces, four app steps with one iPhone, and a sample week for weather and campus rules. "One shirt, three plans" becomes the plan buttons above the closet.
- 2026-12-26 The website uses the 2C aparador and the hanging tag too, so it matches the app. This replaces the folded C.
- 2026-12-26 App redesign, from a Mobbin comparison (Whering, Alta, Depop) and two outside audits. Cabinets use light oak inside a walnut frame because five of the nine sample garments had under 2:1 contrast on the dark wood.
- 2026-12-26 Today is a swipeable rack: flick through tops, bottoms and shoes, and Keep holds a row. This replaces the swap sheet, and swiping no longer keeps a piece by itself (supersedes 2026-12-17). The week strip becomes a planner sheet behind the calendar icon (supersedes "week strip on Today", 2026-12-17). The "add more pieces" card moves to Closet.
- 2026-12-26 Bottom navigation is a hanging clothes tag on a brass rail instead of the system tab bar. It stays still with Reduce Motion.
- 2026-12-26 You opens with pieces waiting for a turn and the campus week. Account, data and the testing switch move to a Privacy and data page; the switch is in debug builds only.
- 2026-12-26 The app logo is the original 2C aparador from the 23 Dec logo drafts, chosen for its clean look over the other aparador, hanger and outfit marks. It replaces the wood "CLO" app icon and joins the wordmark on the welcome screen. The art is enlarged from a 512 px image, so get the source file before the App Store release. Known risk: it can read as a door; not tested with students yet.

- 2026-12-22 Android garment cutouts use MediaPipe Interactive Segmenter only (`tasks-vision` 0.10.x, `magic_touch.tflite` bundled in the app). No ML Kit and no Google Play services. CLO taps the photo centre automatically; if the cutout is wrong, the user taps the piece. Tested on an Infinix X6731: IoU 0.99 for one garment and for a garment picked from a messy wardrobe, about 0.2 s on CPU, 282 MB peak. Pass the tap in pixels: 0.10.x treats `NormalizedKeypoint` values as pixels. Costs about 20 MB per device and needs Android 9 (minSdk 28). Stay on 0.10.x until Google publishes the model bundle that 1.x needs. Neither model separates garments that touch or are worn, so the add flow asks for one piece, laid flat or hung. iOS keeps Apple Vision.

- 2026-12-22 Android adds MediaPipe Interactive Segmenter (`tasks-vision` 0.10.x with `magic_touch.tflite`) as the "tap the piece" fallback and for phones without Google Play services. Tested on the Infinix X6731: one tap picked the right garment from a messy wardrobe (IoU 0.99, ML Kit 0.44) and one item from a 9-piece flat lay, in about 0.2 s on CPU. Pass the tap in pixels: 0.10.x ignores the `NormalizedKeypoint` name and treats values as pixels. Costs about 20 MB per device and needs Android 9 (minSdk 28). Stay on 0.10.x until Google publishes the model bundle that 1.x needs. Neither model separates garments that touch or are worn. Superseded.

- 2026-12-22 Android garment cutouts use ML Kit Subject Segmentation (`16.0.0-beta1`) on the phone, with the foreground mask and bitmap only. Never enable `enableMultipleSubjects`: it crashed every time on an Infinix X6731 (MediaTek MT6891). Tested on that phone: one garment per photo scored IoU 0.98–0.99 on plain and textured backgrounds in about 0.4 s. Messy-room and worn photos kept everything in frame, so the add flow asks for one piece, laid flat or hung, and keeps the original photo if the model is not downloaded yet. Still to test: real camera photos and a tap-to-select fallback. Superseded.

- 2026-12-20 The lookbook cover now opens with the headline "Open your closet. Know what to wear.", one line and a "Try the sample closet" button above the C, L, O portraits. This replaces the image-only cover. "How it works" gets its own heading.

- 2026-12-20 Website gets a Pricing section (Free: 30 pieces, like and share; Premium: unlimited pieces and posting) with no price shown yet, and a photo-privacy FAQ. Prompted by a competitor (wearthat.fit) showing peso pricing.

- 2026-12-20 Lead the sample closet with a scroll-driven spiral of nine pieces. Replace the suggestion panel with iOS simulator screenshots using the website garments.

- 2026-12-20 Keep the lookbook cover image-only. Scrolling reveals the three outfits and day labels.

- 2026-12-20 Show one outfit as a flat lay and switch to the circular browser on demand to avoid repeating garments. Add three campus examples, the iPhone walkthrough and FAQ to the landing page.

- 2026-12-20 Keep saved outfits and packing in Saved. The footer crops the geometric CLO wordmark halfway at the page edge. Its width and weight change with scroll and it links back to the lookbook.

- 2026-12-19 Make the photographic CLO wordmark the interactive cover. The letters unfold into three selectable looks and reverse as visitors scroll back.
- 2026-12-19 The website pairs a folded C with the wordmark. The lookbook opens a sample closet with local saves so visitors can try CLO before launch.
- 2026-12-19 Build the standalone landing page from `website/` and shared kit assets. Keep research screenshots and private garment cutouts out of the site.
- 2026-12-19 The website shuffle highlights a portrait in the lookbook to avoid repeating it beside garment cutouts.
- 2026-12-19 The website concept leads with three portraits of the same jeans in different outfits, followed by a wardrobe shuffle to show how CLO works.
- 2026-12-19 Design tokens live in `kit/tokens.json` and generate Swift, Kotlin and CSS (`make tokens`). Views use tokens, not raw hex or sizes.
- 2026-12-19 Android gets a Compose port of the design kit and a gallery app only. iOS stays the product app.
- 2026-12-19 `kit/index.html` is the visual reference for the design system. It uses flat garment silhouettes, not the team cutouts.
- 2026-12-19 `make verify` (token check, iOS tests, Android build) is the bar for done.
- 2026-12-18 CLO uses rounded, single-stroke template icons for its five tabs and recurring outfit, photo, and weather actions.
- 2026-12-18 The iOS welcome screen uses an original editorial wardrobe image with feminine and unisex pieces, the CLO tagline, and walnut controls on cream. The three setup steps share its type, spacing, palette, and rounded panels. The weather step shows a rainy-day footwear example beside the location choices.
- 2026-12-17 Build everything in the plan now, including community (overrides the plans.md suggestion to wait). Backend: Supabase (email code sign-in, closet backup, posts). Free: 30 pieces, can like and share. Premium: unlimited pieces and posting; StoreKit test-only for now.
- 2026-12-17 Like counts are hidden in the community feed so posts don't read as a style score. Report, block, and auto-hide after 3 reports.
- 2026-12-17 Tabs: Today, Closet (Pieces/Looks), Add, Community, You. Planner lives on Today as a week strip. Campus dress code is set per weekday (Free dress, Campus rules, Uniform).
- 2026-12-17 Onboarding: pick starter pieces like yours (one top, bottom, shoes), set campus week, then ask for location with a Manila fallback.
- 2026-12-17 Native iOS app started in SwiftUI + SwiftData (`app/`), iOS 18+, on-device storage only. Weather from Open-Meteo (Manila default, location opt-in, manual Hot/Rainy/Mild override).
- 2026-12-17 UX from Mobbin refs (Alta, Whering): "add more pieces" nudge on Today, batch photo import with per-item review and an original/cutout toggle, counts on closet filter chips.
- 2026-12-17 Swapping a piece also keeps it; kept pieces and shuffle reset each day.
- 2026-12-17 Free/premium split drafted in `docs/plans.md`. Proposed only; target launch 2027-01-27 (to confirm).
- 2026-12-16 Dedicated repo created at `~/Documents/clo`; docs here are the agent context.
- 2026-12-16 Mobile first: CLO is a phone app; prototypes target 390 × 844 with bottom navigation.
- 2026-12-16 First interactive HTML prototype built from the December branding plan.
- 2026-12 Brand: warm wooden wardrobe, walnut/cream palette, DM Sans (see `docs/brand.md`). Supersedes v2.
- 2026-12-05 v2 "Forecast + Hang tag", light only, keep sticker cutouts. Superseded.
- 2026-12-05 v1 pastel-sticker look dropped as generic.
