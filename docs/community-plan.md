# Community and Neon: plan for a parallel session (2026-12-31)

The Community screens are already built on iPhone (`app/CLO/CommunityView.swift`): feed, like, share, report, block, delete, and a composer that posts a saved look. They stay hidden behind a message because there is no server. So Community is mostly the server from `docs/neon-plan.md`, then connecting these screens.

## What it is

- People post an outfit from their saved looks: a picture of the clothes and a short caption. No photos of people.
- Others can like, share, report or block. Like counts stay hidden, so a post is never a score (2026-12-17).
- Any account can post, like and share.
- Accounts are optional. CLO keeps working without one.

## Order

| Step | Work | Done when |
|---|---|---|
| 1. Prove it | Neon project, sign in with an emailed code from the iPhone app, restart, delete the account | It works on the iPhone |
| 2. Server | Tables, one function, private and public photo buckets | Tests show user A can't read or change user B's data |
| 3. Sign-in and backup | Rewrite `Cloud.swift`, keeping its function names so screens barely change. Remove Supabase | Closet survives a delete and restore |
| 4. Community on iPhone | Connect the feed, composer, likes, reports, blocks and usernames | Two accounts can post, like, report and block each other |
| 5. Safety | Word filter for captions and usernames, 3 reports hide a post, a page to review reports, a contact address | Every report can be read and acted on within a day |
| 6. Android | Sign-in and backup first, then Community | Same tests as iPhone |

Steps 1 to 3 are phases 1 to 3 of `docs/neon-plan.md`. Step 5 is required: the App Store rejects apps with user posts that can't filter, report, block and be contacted.

## Who touches what

Two sessions run at once, each in its own worktree and branch. Never both in one folder.

| | Session A: recap | Session B: Neon and Community |
|---|---|---|
| Branch | `recap-*` | `neon-server`, from `neon` |
| Owns | `TodayView`, `Morning`, `SavedView`, the widget, new recap files | `Cloud.swift`, `CommunityView`, `server/`, `supabase/` |
| Shared, keep edits small | `YouView`, `Models.swift`, `CLOApp.swift`, `project.yml`, tests, `docs/decisions.md`, `docs/product.md` | same |

- Session B needs the wear diary (`Wear` in `Models.swift`) in the backup. It doesn't change how the diary works.
- Merge `main` into the branch before every PR. Small PRs, one step each.
- One simulator each. Session A uses "iPhone 17 Pro". Session B uses "CLO Logo Lab". Builds use separate `-derivedDataPath` folders.
- Only session A installs on the phones, or their closets could get mixed builds.

## Decided (2026-12-31)

1. The Neon project goes in the `gerald-proj` organization, region Singapore. Other projects there are not touched.
2. Everyone with an account can post at first, so the feed isn't empty. Premium keeps unlimited pieces. This replaces "posting is Premium" (2026-12-17). The website must stop saying posting is Premium before Community goes live.
3. A post hides itself after 3 reports, until someone checks it. Gerald reviews reports from the review page. A new report sends an email.
4. Community stays switched off for the public until step 5 is done and Gerald says go. Sign-in and backup can ship without it.
5. The contact address is a new one made for CLO, never a personal address. Gerald makes it before step 5.
