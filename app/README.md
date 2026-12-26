# CLO iOS app

SwiftUI, SwiftData, iOS 18+. Generated with XcodeGen.

```sh
brew install xcodegen   # once
cd app && xcodegen generate && open CLO.xcodeproj
```

Install on a connected iPhone (free Personal Team, re-run every 7 days):

```sh
xcodebuild -project CLO.xcodeproj -scheme CLO -destination 'id=<device-udid>' -derivedDataPath /tmp/clo-dd-dev -allowProvisioningUpdates DEVELOPMENT_TEAM=<team-id> build
xcrun devicectl device install app --device <device-udid> /tmp/clo-dd-dev/Build/Products/Debug-iphoneos/CLO.app
```

## Supabase (accounts, backup, community)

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
| `CLO/Models.swift` | `Item`, `Look`, kept pieces, sample closet |
| `CLO/Stylist.swift` | Outfit picking and the one-line reason |
| `CLO/Weather.swift` | Open-Meteo weather, optional location, manual override |
| `CLO/Tagger.swift` | On-device background removal and tag guesses (Vision) |
| `CLO/Cloud.swift` | Supabase sign-in, backup/restore, community |
| `CLO/Store.swift` | Premium (StoreKit 2) and the 30-piece free cap |
| `CLO/*View.swift` | Onboarding, Today, Closet, Looks, Add, Community, You |

Notes:

- Background removal and the label classifier need a real device. The Simulator falls back to the full photo.
- Sample garments come from team mockups with unconfirmed rights. Replace them before TestFlight or any release.
- DM Sans is under the SIL Open Font License (`CLO/Fonts/DMSans-OFL.txt`).
- Weather sends a location rounded to about 1 km to Open-Meteo, or Manila if location is off.
