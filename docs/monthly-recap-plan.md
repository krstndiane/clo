# Monthly recap: build plan (2026-12-28)

A picture of your month in clothes, made to share. "18 outfits from 14 pieces."
Both apps, on the phone only, no new dependencies. Target: ready for February 1, showing January.

Second opinion: Gemini Neon reviewed this plan. What changed because of it is marked **[G]**.

**Goal:** make people proud of the clothes they own, and let friends discover CLO. Success is recaps shared, not time in the app.

## What stands in the way

CLO stores only the last day and the number of times each piece was worn. It doesn't know which pieces were worn together or on which day, so past months can't be rebuilt. The first full recap is January 2027.

## 1. The wear diary (first, and worth shipping alone)

- New record `Wear`: day, the piece IDs, and whether it rained. Written by "Wear this", removed by its Undo.
- One record per outfit per day. A second, different outfit the same day is a second record. The same one twice is one.
- Uniforms are not logged, and those days don't count against anyone. "Pick an outfit anyway" is a real outfit, so it is.
- Deleting a piece keeps the day but drops the piece, like looks do. "Delete everything" clears the diary. **[G]** Backup waits until accounts are connected.
- **[G]** Starter pieces are marked as samples and never appear in a recap.
- Old closets open with an empty diary.

## 2. Make logging effortless

People forget to tap "Wear this", and an empty diary makes an empty recap.

- The morning reminder gets a "Wearing it" button that logs without opening CLO.
- **[G]** No question on Today about yesterday: it would interrupt a rushed morning. Instead, the week planner shows the last 2 days, and tapping one logs it.
- Not taken: Gemini preferred the button on the widget. The reminder is simpler and safer to build first; the widget can follow.

## 3. The numbers

| Shown | Rule |
|---|---|
| Headline | "18 outfits from 14 pieces". **[G]** Only when there are more outfits than pieces. Otherwise "7 outfits in January" |
| **[G]** "Carried January" | A tag on the piece of clothing worn on the most days, if more than one. No count, so nobody gets teased for repeats. Not shoes or bags: they would win every month |
| Colours | The two or three main colours, as dots. Named when no day was rainy |
| Rainy days | "Dressed for 6 rainy days". Left out if none |

- Never a score, a percentage of the closet, a streak, or the word "only". Never "you didn't wear".
- **[G]** Ready from 3 outfits, not 5: many students wear a uniform most days. Under 3, the card in You shows "2 of 3 outfits".
- **[G]** Cut "Welcome back".

## 4. Where it lives

- **You:** a "January so far" line, then the finished recap. Past months stay there, newest first.
- **Today:** for the first 3 days of a month, one card: "Your January is ready." It goes away once opened or dismissed.
- **[G]** No extra notification. It would reach few people, since the reminder is off by default.

## 5. The picture

- 1080 x 1920 for Stories, made on the phone and sent through the system share sheet.
- Night by default, with a switch to Day (Gerald, 2026-12-31).
- **[G]** One direction: the aparador. The calendar leaves blank squares on uniform days, and one giant cutout shows rough edges.
- Top to bottom, inside the Stories safe area: month, headline, the open aparador with 4 to 6 outfits on two rails, the "Carried January" tag, colours and rainy days, the CLO logo.
- **[G]** Which outfits: the most worn piece first, then the ones that differ most. 3 outfits make a one-rail closet.
- **[G]** Text on cream or on the night, never on wood. No web address until CLO has its own short domain.
- **[G]** Clothes only. No names of pieces, no person's name, place or dates: "Ateneo org shirt" says too much.
- Preview first. Tap an outfit to hide it: another takes its place and the numbers follow.

## Checks

Unit tests on both apps for the numbers, undo, two outfits in a day, deleted pieces, month edges in Manila time, uniform days and old closets. The picture with 3, 7, 18 and 31 outfits, light and dark clothes, long names. Reminder button with the app closed. Second opinions: Gemini Neon on this plan, Codex Astra 6.3 on the code.

## Order

1. Wear diary on both apps, right away, so January is complete.
2. "Wearing it" on the reminder, and logging the last 2 days in the planner.
3. The recap screen and picture.
