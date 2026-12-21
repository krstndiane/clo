# CLO Android kit

Jetpack Compose port of the CLO design kit, plus a one-screen gallery app. There are no product screens yet; iOS (`../app`) is the app.

Needs Java 17 and the Android SDK (compileSdk 36, minSdk 26).

```sh
make android                                    # from the repo root
adb install -r app/build/outputs/apk/debug/app-debug.apk
adb shell am start -n app.clo/.MainActivity
```

| File | What |
|---|---|
| `app/src/main/java/app/clo/kit/Tokens.kt` | Generated from `../kit/tokens.json`. Do not edit |
| `app/src/main/java/app/clo/kit/CloKit.kt` | DM Sans, wardrobe pieces and controls. Mirrors `../app/CLO/Theme.swift` |
| `app/src/main/java/app/clo/kit/KitGallery.kt` | Gallery screen, also a 390 × 844 `@Preview` |
| `app/src/main/res/font/dm_sans.ttf` | DM Sans variable font (SIL OFL, `app/src/main/DMSans-OFL.txt`) |

Versions: Gradle 9.3.1, AGP 8.12.0, Kotlin 2.1.20, Compose 1.9.3. No Material 3, the kit draws its own controls.
