# CLO design system

One set of tokens and components for iOS, Android and web. Open `index.html` in a browser to see all of it.

## Files

| File | What |
|---|---|
| `tokens.json` | Source of truth: colour, wood tones, type, space, radius, heights |
| `gen.py` | Writes the three generated files below. `--check` fails if any is stale |
| `tokens.css` | Generated. CSS custom properties for web |
| `../app/CLO/Tokens.swift` | Generated. Swift tokens |
| `../android/app/src/main/java/app/clo/kit/Tokens.kt` | Generated. Kotlin tokens |
| `index.html` | Visual reference with a working Today screen built from the kit |
| `DMSans.ttf` | Font copy for the page (SIL OFL, `DMSans-OFL.txt`) |

## Change a token

1. Edit `tokens.json`.
2. Run `make tokens`. In Claude Code a hook runs it for you after the edit.
3. Run `make verify`.

## Tokens

| Group | Swift | Kotlin | CSS |
|---|---|---|---|
| Colour | `Color.walnut` | `CloColor.Walnut` | `var(--walnut)` |
| Wood tone | `WoodTone.rail` | `WoodTone.Rail` | `var(--wood-rail)` |
| Type | `.font(.cloTitle)` | `CloType.Title` | `font: var(--type-title)` |
| Space | `Space.screen` | `Space.Screen` | `var(--space-screen)` |
| Radius | `Radius.button` | `Radius.Button` | `var(--radius-button)` |
| Height | `Height.tap` | `Height.Tap` | `var(--height-tap)` |

Type styles: display 34, title 32, heading 22, subheading 18, button 16, body 15, label 14, caption 13, small 12.

## Components

Swift lives in `app/CLO/Theme.swift`. Kotlin lives in `android/app/src/main/java/app/clo/kit/CloKit.kt`. Web lives in `index.html`.

| Component | Swift | Kotlin | Web |
|---|---|---|---|
| Wood | `Wood()` | `Wood()` | `.wood` |
| Light strip | `LightStrip()` | `LightStrip()` | `.light` |
| Cabinet | `Cabinet { }` | `Cabinet { }` | `.cabinet` |
| Rail | `Rail()` | `Rail()` | `.rail` |
| Shelf | `Shelf()` | `Shelf()` | `.shelf` |
| Hanger | `Hanger(fit:)` | `Hanger()` | `#hanger` symbol |
| Hung garment | `Hung`, or `HungItem` for a closet piece | Not yet: it comes with the Android wave, an agreed exception to changing all three | `#hung-top`, `#hung-bottom` |
| Filled button | `.buttonStyle(.filled)` | `FilledButton` | `.btn.filled` |
| Outline button | `.buttonStyle(.outline)` | `OutlineButton` | `.btn.outline` |
| Round icon | `RoundIcon` | `RoundIcon` | `.round` |
| Chip | `Chip` | `Chip` | `.chip` |
| Pill button | `.buttonStyle(.pill)`, `.pillDark` | `PillButton` | `.pill` |
| Add slot | `AddSlot` | `AddSlot` | `.add-slot` |
| Tag bar | `TagBar` | `TagBar` | `.tagbar` |
| Screen header | `ScreenHeader` | `ScreenHeader` | `.hdr` |
| Toast | `ToastView` + `Toast` | `ToastView` + `Toast` | `.toast` |

Previews: the `Kit` preview at the end of `Theme.swift`, and the `KitGallery` preview in `android/app/src/main/java/app/clo/kit/KitGallery.kt`, in Android Studio.

## Rules

- Wood only where clothes are shown. Text and controls sit on cream. Piece names and add slots are the only words on wood, in ink.
- Warm light is a glow, never text. Sage is never small text.
- Tap targets are at least 44 pt/dp.
- Text scales with the reader's text size. Swift fonts use `relativeTo:`; Compose uses `sp`.
