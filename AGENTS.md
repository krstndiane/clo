# CLO — agent context

Read this first. It is the source of truth for what CLO is. Update the docs here when a decision changes; do not leave the change only in chat.

## What CLO is

A mobile app that helps you get more outfits from the clothes you already own.
Tagline: **Open your closet. Know what to wear.**

You photograph your clothes once. Each morning CLO shows your wardrobe and suggests an outfit that fits the day: weather (heat, rain), commute and dress code. You can keep one piece ("I'm wearing these jeans") and shuffle the rest.

CLO does not push shopping and does not judge style.

## Who it is for (proposed, not yet validated)

Filipino students deciding what to wear around heat, rain, commuting and campus dress codes. Interviews are still needed to confirm this.

## Platform

Mobile first (phone). Native iOS app in SwiftUI (`app/`), iOS 18+. HTML prototypes in `prototypes/` stay as references.

## Where things are

| Path | What |
|---|---|
| `docs/product.md` | Vision, users, core loop, screens, hypotheses, roadmap, open questions |
| `docs/brand.md` | Current visual identity and voice (Dec 2026 branding plan) |
| `docs/plans.md` | Proposed free vs premium split and its assessment (not decided) |
| `docs/decisions.md` | Dated decision log, newest first |
| `design/brand/CLO-Branding-Plan-2026-12.pdf` | Current branding plan with 4 mock screens |
| `design/CLO-App-Design-board-v1.html` | Older v1 design board (superseded look; source of garment cutouts) |
| `app/` | SwiftUI iOS app (XcodeGen). See `app/README.md` |
| `supabase/schema.sql` | Database, storage and security rules for accounts, backup and community |
| `prototypes/` | Interactive HTML prototypes, their QA reports and screenshots |

## Rules for agents

- Mobile first. Design for a 390 × 844 phone; desktop is a preview only.
- Follow `docs/brand.md`. Wood only where clothes are shown; text and controls on plain cream.
- Keep copy short, friendly and direct. Sentence case. See the voice table in `docs/brand.md`.
- Treat weather logic, tag auto-fill and recommendations as unconfirmed ideas until `docs/decisions.md` says otherwise.
- Garment cutouts come from team mockups with unconfirmed rights. Do not publish them.
- Prototypes are standalone, offline HTML files. Name new ones `prototypes/<name>-YYYY-MM-DD.html` and never overwrite an older one.
- Record any product or design decision in `docs/decisions.md` with the date.
