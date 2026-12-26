# Free vs premium (proposed)

Source: notebook sketch, 2026-12-17 (`docs/notes/free-vs-premium-sketch-2026-12-17.jpg`). This is the original proposal. The split that shipped is in `docs/decisions.md` (2026-12-17): the planner, dress codes and liking are free; unlimited pieces and posting are Premium.

## What the sketch says

Target date: January 27, 2027. The year is written over, so confirm it.

| Free | Both | Premium |
|---|---|---|
| Upload up to 10 items | Weather-aware | Unlimited uploads |
| Suggests what *types* of clothes to wear | Calendar planner | Suggests exact pieces from your closet |
| Make an account, like and share | Community | Can post |

The list at the top of the page puts weather-aware under premium, but the diagram puts it under both.

There is also a rough sketch of a "Hi Monday" screen. It shows an outfit card (top and bottom) with an arrow to a second screen that has swipe arrows. This is probably the shuffle gesture.

## Assessment

| Idea | Verdict | Why |
|---|---|---|
| Upload cap on free | Keep, but raise it | A cap is a fair paywall because users hit it after they see value. 10 items is only about 3 outfits, so the shuffle has almost nothing to work with. Start at 25–30 and test. |
| Exact pieces from your closet = premium | Drop | This is the core promise ("Open your closet. Know what to wear."). A free user would upload 10 items and then get generic advice that ignores them. Keep it free and charge for more items or extras. |
| Clothing types only (free) | Drop | Any weather app can say "wear something light." It is not a reason to install CLO. |
| Weather-aware | Free | Heat and rain are the main pain for the target user, and the Today screen depends on weather. Settle the conflict in the sketch as free. |
| Calendar planner | Later | The roadmap already lists it as "can wait." It fits premium well after launch (plan the week, campus dress-code days). |
| Account | Keep, but don't require it first | Needed for backup and sync. Let users get a first outfit before they sign up (roadmap item 1). |
| Community, like, share, post | Cut from launch | It conflicts with "does not judge style," because likes are judgement. It also needs moderation and privacy work for students and is the largest feature here. Free users who can like but not post would see an empty feed. |

## Suggested split for the January 27 launch

About 6 weeks away, with no stack chosen and no interviews done, the scope should stay at the core loop.

- **Free:** up to ~30 items, daily weather-aware outfit from your own closet, keep and shuffle, saved looks.
- **Premium (later):** unlimited items, calendar planner, dress-code schedules, outfit history and stats.
- **Not at launch:** community and social posting.

## Price

2026-12-26: Premium is $5 a month or $55 a year, in US dollars (12 months for the price of 11). The website and `app/CLO/Products.storekit` match. Still to do: create the products in App Store Connect with these as the US price. The App Store shows and charges each country in its own currency, so check the peso price it sets for the Philippines.

## Open questions

- Will Filipino students pay at all, and how much? Add this to the interviews. Payment would likely be through GCash or Maya.
- Is the cap counted in items or outfits?
- Is the launch a prototype test or a store release?
