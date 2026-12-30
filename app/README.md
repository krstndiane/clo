# CLO iOS app

SwiftUI, SwiftData, iOS 18+. Generated with XcodeGen.

```sh
brew install xcodegen   # once
cd app && xcodegen generate && open CLO.xcodeproj
```

Install on a connected iPhone (free Personal Team, re-run every 7 days). Set `DEVELOPMENT_TEAM` in `Config.xcconfig` first:

```sh
xcodebuild -project CLO.xcodeproj -scheme CLO -destination 'id=<device-udid>' -derivedDataPath /tmp/clo-dd-dev -allowProvisioningUpdates build
xcrun devicectl device install app --device <device-udid> /tmp/clo-dd-dev/Build/Products/Debug-iphoneos/CLO.app
```

## Neon (accounts)

Fill in `NEON_AUTH_URL` and `NEON_API_URL` in `Config.xcconfig` (see `../server/README.md`). Without them there is no sign-in and the app works offline.

The live test signs in on the server's test copy. It needs the addresses in `../server/README.md`, each with `TEST_RUNNER_` in front.

## Supabase (backup, community; being replaced by Neon)

1. Create a free project at supabase.com.
2. SQL Editor: run `../supabase/schema.sql`.
3. Authentication > Email Templates > Magic Link: put `{{ .Token }}` in the body so emails carry a 6-digit code.
4. Copy `Config.example.xcconfig` to `Config.xcconfig` and fill in the Project URL and anon key (Project Settings > API). Then `xcodegen generate` and rebuild.

Without it the app works offline; Community and sign-in show a setup note.

## Premium

`CLO/Products.storekit` has test products. They load only when run from Xcode. On a phone installed another way, use You > Privacy and data > Premium (testing). It is in debug builds only.

Build and test from the repo root: `make ios`, `make ios-test`.

| File | What |
|---|---|
| `CLO/Tokens.swift` | Generated from `../kit/tokens.json` by `make tokens`. Do not edit |
| `CLO/Theme.swift` | Design kit: DM Sans, wood, light strip, cabinet, rail, shelf, hanger, buttons, chip, add slot, tag bar, toast. `Kit` preview at the end |
| `CLO/Models.swift` | `Item`, `Look`, `Plan`, `Clash` (pairs to skip), `Choice` (what is settled for today), sample closet |
| `CLO/Stylist.swift` | Outfit picking and the one-line reason |
| `CLO/Tone.swift` | Colour names and how they sit together |
| `CLO/Morning.swift` | The next seven days: snapshot, reminder and its settings |
| `Shared/`, `CLOWidget/` | What the app and widget share, and the widget |
| `CLO/Weather.swift` | Open-Meteo weather, optional location, manual override |
| `CLO/Splitter.swift` | Finds each piece in a photo and guesses its type (Vision) |
| `CLO/Tagger.swift` | Photo to cutout, colour and tags |
| `CLO/Neon.swift` | Sign-in and calls to `../server` |
| `CLO/Cloud.swift` | Who is signed in, backup/restore, community |
| `CLO/Store.swift` | Premium (StoreKit 2) and the 30-piece free cap |
| `CLO/*View.swift` | Onboarding, Today, Closet, Looks, Add, Community, You |

Notes:

- Background removal and the label classifier need a real device. The Simulator falls back to the full photo.
- The sample garments are AI-generated. The first nine match the website.
- The widget reads the `group.app.geraldb.clo` app group. The closet itself is pinned to the app's own folder in `CLOApp.closet()`: without that, SwiftData would move it into the group and it would look empty.
- Photos are read best with a little space between pieces. Touching clothes come out as one.
- DM Sans is under the SIL Open Font License (`CLO/Fonts/DMSans-OFL.txt`).
- Weather sends a location rounded to about 1 km to Open-Meteo, or Manila if location is off.
