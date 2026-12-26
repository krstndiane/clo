# Full closet: build plan (2026-12-26)

Four features, one branch (`app/full-closet`), one PR. Research and reasons: `docs/decisions.md`, 2026-12-26.

Rules for all four: on the phone only, no new dependencies, existing closets keep every piece, look and plan, and nothing judges style.

Second opinion: Codex Astra 6.3 reviewed this plan and the code it touches. What changed because of it is marked **[A]**.

## 0. First, make it safe

- **[A]** Dates: `Plan.key` used UTC, so in Manila the day changed at 8 AM and the planner read the wrong forecast. One local day key everywhere.
- **[A]** Adding an app group lets SwiftData move the closet to a new, empty store. Pin the store to where it is (`groupContainer: .none`) and test an update over a real older closet.
- **[A]** One `Choice` type owns what is kept, showing and left out for the day. Today, the piece page, looks and Undo all go through it, so a dress can never sit beside a top.
- **[A]** Backup also removes plans that were cleared here. Before, they came back on restore.

## 1. Dresses, jackets and bags

**Now:** tops, bottoms and shoes only.

**Data**

- `Category` gains `dress` ("Dresses"), `jacket` ("Jackets", includes hoodies and cardigans worn open) and `bag` ("Bags"). The raw value is stored text, so no migration. `Category.core` = top, bottom, shoes. Order: top, bottom, dress, jacket, shoes, bag.
- An outfit is still `[Category: Item]`: a top and bottom **or** a dress, plus shoes, plus an optional jacket and bag. Never a dress with a top or bottom.

**Suggestions**

- A kept dress makes it a dress day. A kept top or bottom makes it a top-and-bottom day. Otherwise both compete.
- Bags are suggested when you own one. Jackets are suggested only when it is cool, because most days in Manila are hot. Anyone can still add one for a cold classroom.
- "No jacket" and "No bag" last for the day.

**Screens**

- Today: a cream strip under the rack holds up to three pills: Dress (switches between a dress and a top with a bottom), Jacket and Bag (thumbnail and a menu with "None"). Each shows only if you own one. **[A]** This replaces hiding dresses at the end of the tops row and putting pills on the wood.
- Closet: dresses, jackets and bags get a shelf once you own one. Before that, one "Add a dress, jacket or bag" slot sits at the end.
- Looks, the share image, the week planner and the widget draw all six kinds.
- Onboarding stays at three.

## 2. Morning outfit: reminder and widget

**Now:** CLO never reaches out.

- **One source:** `Morning` works out the next 7 days (plan, else suggestion) while CLO is open and again when it leaves the screen, and writes a small snapshot plus pictures to an app group. The reminder and the widget both read it, so they always agree. The first open of a day adopts that day's snapshot, so Today shows the outfit the reminder promised.
- **Reminder:** a local notification with the outfit picture and one line ("Rain likely. Blue oxford, wide denim, loafers."). Default 6:30 AM. Off until asked for. Uniform days stay quiet. After 7 days without opening CLO it stops by itself.
- **Asking:** one time, after the first "Wear this", then always in You. If notifications are blocked, link to Settings.
- **Widget:** small and medium for the Home Screen, plus one for the Lock Screen. It moves to the next day at midnight without opening the app.
- **[A]** A changed forecast keeps the promised outfit, and Today says what changed. The widget shows "Open CLO" once its days run out, and marks clothes as private on a locked phone. Delivered reminders are removed on a wipe too.
- "Delete everything on this phone" also clears the snapshot, pictures and reminders.

## 3. One photo, many pieces

**Now:** one piece per photo, and the type guess often fails: the system classifier has no "shirt", "skirt", "trousers" or "dress".

- Vision already returns each object in a photo separately. Test on this Mac: 9 pieces on one sheet gave 11 objects, because some shoe pairs count as two.
- It only returns the most obvious objects: on two realistic photos it missed the shoes and a bag. So CLO looks again inside the largest empty areas. That found every missed piece.
- Split by object, drop specks, and join two similar shoes that sit side by side.
- Touching clothes come out as one piece. The Add screen asks for a little space between them.
- **[A]** Photos are read one at a time to keep memory low.
- Guess the type from the classifier first (shoes, bags, jackets, jeans), then from the outline: two legs is a bottom, wide shoulders is a top, narrow waist and wide hem is a skirt, long with no legs is a dress. **[A]** When unsure, ask.
- The review list groups the pieces from one photo with "Use as one piece" to undo the split.
- The free limit is counted from the database on every add, because "Add all" can pass 30 today.

## 4. Smarter matching

**Now:** picks by weather, dress code and rotation. Colours are ignored.

- Score whole outfits, not single pieces. **[A]** A dress counts twice, so it competes fairly with a top and bottom. Add how the colours sit together, plus a small bonus for pairs you saved as a look.
- Colours: neutrals go with everything, one bold colour is good, similar colours are fine, two unrelated bold colours lose points. Weather and dress code always outweigh colour.
- Shuffle walks from the best outfit down and avoids repeating the last few pieces.
- **Not this combo:** a button on Today lists the pairs showing. Pick one and CLO stops suggesting that pair, with Undo. The piece's page lists its blocked pairs so they can be allowed again.
- **[A]** Blocked pairs are filtered out, not just scored down. If nothing else is left, CLO shows the outfit and says so.
- **[A]** Pieces are copied into plain values once per pass, never read from the database inside the scoring loop.
- Colour becomes a list with swatches instead of free text. Old text stays.

## Not now

- **[A]** suggested "In the laundry" before colours. Good idea and next in line, but outside these four.
- **[A]** suggested leaving pictures and the Lock Screen widget for later. Kept: pictures fall back to text, and the Lock Screen widget only shows if someone adds it.

## Checks and results

| Check | Result |
|---|---|
| Unit tests: outfit shapes, colours, skipped pairs, shuffle, days, schedule, snapshot, splitting | 34 pass |
| Older closet opened by the new version | Pass, in a test and in the Simulator |
| Splitter on this Mac | 28 of 29 pieces with the right type, 7 photos. The photos were AI-made |
| Splitter on real photos (openly licensed, not in the repo) | Laid out with space: 8 of 8 pieces cut out cleanly in two photos, phone and sunglasses ignored. Three wrong type guesses found and fixed: folded trousers, boots as sandals, a person as shoes. Piles and clothes on a chair stay one piece |
| Changed screens, small iPhone, very large text | Pass in the Simulator |
| VoiceOver names on Today | Every control has one. Not listened to with VoiceOver on |
| Reduce Motion | Works, but rows still slide as they did before |
| Reminder | Delivered in the Simulator, without its picture: the Simulator couldn't make the thumbnail |
| Home Screen and Lock Screen widgets | All three pass in the Simulator |
| Codex Astra 6.3 | One round on this plan, five on the code, ended on merge. The real-photo fixes came after, when its usage limit was reached |
| Tinted Home Screen widgets | Not checked |
| Real iPhone: camera, splitting, reminder picture | Not checked. Back up the closet, install over it, compare |
