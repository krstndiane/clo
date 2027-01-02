# CLO

Open your closet. Know what to wear.

A phone app that helps you get more outfits from the clothes you already own. You photograph your clothes once; each morning CLO suggests an outfit for the weather, your commute and your campus dress code.

## Start here

- **People:** read `docs/product.md`, then `docs/brand.md`. Open `kit/index.html` to see the design system.
- **Agents:** read `AGENTS.md`. It has the map, commands, workflow and rules.

## Repo

| Folder | What |
|---|---|
| `app/` | iOS app, SwiftUI, iOS 18+ |
| `android/` | Android design kit and gallery, Jetpack Compose |
| `kit/` | Design system: tokens, generator, visual reference |
| `docs/` | Product, brand, plans, decision log |
| `server/` | The server between the apps and Neon, and its database |
| `website/` | Static landing page. Run `make website` and serve `dist/`. A merge to `main` publishes it to https://clo.pdyntech.com; `make deploy` does it by hand |
| `prototypes/` | HTML prototypes and QA reports |
| `design/` | Branding plan PDF |

## Build

Needs Xcode, XcodeGen (`brew install xcodegen`), Java 17 and the Android SDK.

```sh
make help      # list targets
make ios       # build the iOS app for the Simulator
make android   # build the Android gallery
make verify    # token check, iOS tests, Android build
```

Device installs are in `app/README.md`, the server in `server/README.md`.
