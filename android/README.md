# CLO for Android

The app in Jetpack Compose, ported from iOS (`../app`), which stays the reference for behaviour, copy and layout. It works offline and keeps everything on the phone, with a backup for people who sign in.

Needs Java 17 and the Android SDK (compileSdk 36). Runs on Android 9 and newer (minSdk 28).

```sh
make android                                    # from the repo root
cd android && ./gradlew :app:testDebugUnitTest  # JVM tests, the same cases as StylistTests.swift
adb install -r app/build/outputs/apk/debug/app-debug.apk
```

For a phone someone will really use, build `./gradlew :app:assembleRelease` instead. A debug build opens tabs with a hitch of up to 0.2 s: on an Infinix ZERO 30, 17% of frames were late, against 1% in release.

Everything is in `app/src/main/java/app/clo/`:

| File | What | iOS |
|---|---|---|
| `Models.kt`, `Tone.kt`, `Stylist.kt`, `Weather.kt` | Clothes, colours, outfit picking, Open-Meteo | Same names |
| `Closet.kt` | The closet: one JSON file written atomically, plus a picture per piece. Pictures are saved before the file names them and deleted after it stops | SwiftData |
| `AppModel.kt`, `MainActivity.kt` | What is on screen, the tabs, the start of a new day | `CLOApp.swift` |
| `TodayScreen.kt`, `ClosetScreen.kt`, `AddScreen.kt`, `YouScreen.kt`, `WelcomeScreen.kt` | The screens. Looks and the piece page are in `ClosetScreen.kt` | `*View.swift` |
| `Neon.kt`, `Cloud.kt`, `Backup.kt`, `AccountScreen.kt` | Sign-in, backup and restore, the closet as the account keeps it, their screens | `Neon.swift`, `Cloud.swift`, `Backup.swift`, `YouView.swift` |
| `Community.kt`, `CommunityScreen.kt` | The feed, posting, reports and blocks | `Community.swift`, `CommunityView.swift` |
| `Splitter.kt`, `Tagger.kt` | Finds and cuts out each piece in a photo, then guesses its kind and colour | Same names |
| `Morning.kt`, `OutfitWidget.kt` | The week ahead, the reminder and the home screen widget | `Morning.swift`, `CLOWidget.swift` |
| `Art.kt` | Draws cutouts and small looks, on screen and into pictures | `Theme.swift`, `MiniLook` |
| `kit/Tokens.kt` | Generated from `../kit/tokens.json`. Do not edit | `Tokens.swift` |
| `kit/CloKit.kt`, `kit/Controls.kt`, `kit/Motion.kt` | The kit, then menus, sheets and switches in its style, then how things press and move | `Theme.swift`, SwiftUI |

`kit/KitGallery.kt` is a 390 × 844 `@Preview` of the kit.

## Good to know

- **Cutouts:** MediaPipe Interactive Segmenter with `assets/magic_touch.tflite` (Apache 2.0). It answers "what is under this point?", in pixels, so `Splitter` picks the points and checks each answer. It needs OpenGL ES 3.1. Without it, photos keep their background.
- **MediaPipe reports usage to Google.** The manifest removes its `TransportBackendDiscovery` service, so nothing is sent. Keep that when updating the library.
- **Emulator:** `-gpu host` on a Mac only has OpenGL ES 3.0. Use `-gpu swiftshader_indirect` to test cutouts. It takes about 15 to 45 seconds a photo there.
- **Reminder:** no exact-alarm permission. It arrives within the hour on a sleeping phone, or when the phone is picked up.
- **Colours in XML:** `res/values/colors.xml` repeats four tokens for the theme, launcher icon and widget. Change them together with `kit/tokens.json`.
- **Sign-in:** needs `NEON_AUTH_URL` and `NEON_API_URL` in `../app/Config.xcconfig`, the same file the iPhone app uses. Without it there are no accounts. The live tests need `../server/.env.test` and are skipped without it.
- **Not here yet:** Reviewing posts (iPhone only), Premium and a Lock Screen widget.

Versions: Gradle 9.3.1, AGP 8.12.0, Kotlin 2.1.20, Compose 1.9.3, tasks-vision 0.10.35. No Material 3. DM Sans is under the SIL OFL (`app/src/main/DMSans-OFL.txt`).
