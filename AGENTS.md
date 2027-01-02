# CLO — agent context

Read this first. It is the source of truth for what CLO is and how to work here. When a decision changes, update the docs. Do not leave it only in chat.

## What CLO is

A mobile app that helps you get more outfits from the clothes you already own.
Tagline: **Open your closet. Know what to wear.**

You photograph your clothes once. Each morning CLO shows your wardrobe and suggests an outfit that fits the day: weather (heat, rain), commute and dress code. You can keep one piece ("I'm wearing these jeans") and shuffle the rest.

CLO does not push shopping and does not judge style.

## Who it is for (proposed, not yet validated)

Filipino students deciding what to wear around heat, rain, commuting and campus dress codes. Interviews are still needed to confirm this.

## Platforms

- **iOS**: the app. SwiftUI, iOS 18+, in `app/`.
- **Android**: the same app in Jetpack Compose, Android 9+, in `android/`. iOS is the reference. No Premium yet, and posts are reviewed on the iPhone.
- **Web**: marketing site in `website/`. HTML prototypes in `prototypes/` and the design system page `kit/index.html`. References only.

## Where things are

| Path | What |
|---|---|
| `docs/product.md` | Vision, users, core loop, screens, hypotheses, roadmap, status |
| `docs/brand.md` | Visual identity and voice |
| `docs/plans.md` | Proposed free vs premium split |
| `docs/decisions.md` | Dated decision log, newest first |
| `kit/` | Design system: `tokens.json` (source), `gen.py`, `index.html` (visual reference). See `kit/README.md` |
| `app/` | SwiftUI iOS app (XcodeGen). See `app/README.md` |
| `android/` | Compose Android app. See `android/README.md` |
| `server/` | The Neon function between the apps and Neon, and its database. See `server/README.md` |
| `website/` | Static marketing site. Run `make website` to build `dist/`, `make deploy` to publish it to Cloudflare. GitHub Actions does that when a website change reaches `main` |
| `prototypes/` | Interactive HTML prototypes, QA reports, screenshots |
| `design/` | Branding plan PDF and the superseded v1 board |

## Commands

Run `make help` for all targets.

| Command | Does |
|---|---|
| `make tokens` | Regenerate `app/CLO/Tokens.swift`, `android/.../kit/Tokens.kt`, `kit/tokens.css` |
| `make check` | Fail if generated tokens are stale |
| `make ios` / `make ios-test` | Build or test the iOS app in the Simulator (`SIM="iPhone 17 Pro"`) |
| `make android` | Build the Android APK |
| `make verify` | `check` + `ios-test` + `android`. Must pass before work is done |

## How to work

1. **Read** this file, then only the doc or folder README your task touches.
2. **Plan** in one or two lines. For anything visual, start from `kit/`, not from raw values.
3. **Change** the smallest set of files. Keep Swift, Kotlin and web names in step (table in `kit/README.md`).
4. **Verify** with `make verify`. For UI, also check it on screen: the Simulator for iOS, an emulator for Android, a 390 px browser for web.
5. **Record** product or design decisions in `docs/decisions.md` with the date. Update `docs/product.md` status if what ships changed.

Project skills in `.claude/skills/`:

- `kit-component`: add or change a kit component on all three platforms.
- `new-prototype`: make a dated offline HTML prototype.

## Rules

- Mobile first. Design for a 390 × 844 phone; desktop is a preview only.
- Use tokens. No hex colours, font sizes or radii in views; add a token to `kit/tokens.json` instead. Never edit generated `Tokens.*` files or `kit/tokens.css`.
- Follow `docs/brand.md`. Wood only where clothes are shown; text and controls on plain cream.
- Keep copy short, friendly and direct. Sentence case. See the voice table in `docs/brand.md`.
- Weather, dress code, rotation and colour rules live in `Stylist.swift` and `Tone.swift`. Their numbers are guesses to tune with real users.
- The garment cutouts in `prototypes/` come from team mockups with unconfirmed rights. Do not publish them or use them in the app or website. The sample pieces in `app/` and `website/` are AI-generated.
- Prototypes are standalone, offline HTML files. Name new ones `prototypes/<name>-YYYY-MM-DD.html` and never overwrite an older one.
- Secrets live in `app/Config.xcconfig` (gitignored). Never commit it.
