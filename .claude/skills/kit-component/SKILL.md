---
name: kit-component
description: Add or change a CLO design kit component or token on iOS, Android and web together. Use when a task touches Theme.swift, CloKit.kt, kit/index.html, kit/tokens.json, or asks for a new button, chip, card, wardrobe piece or colour.
---

# Kit component

The kit has three copies that must match. Change all three or none.

1. **Token first.** New colour, size, radius or type style? Add it to `kit/tokens.json`, then run `make tokens`. Never hand-edit `Tokens.swift`, `Tokens.kt` or `kit/tokens.css`.
2. **Swift.** Edit `app/CLO/Theme.swift`. Use tokens (`Color.walnut`, `.cloButton`, `Radius.button`, `Height.tap`). Add the component to the `Kit` preview at the end of the file.
3. **Kotlin.** Edit `android/app/src/main/java/app/clo/kit/CloKit.kt`. Same name, same parameters where the languages allow. Add it to `KitGallery.kt`.
4. **Web.** Add a CSS class and a demo to `kit/index.html`. Reuse `tokens.css` variables only.
5. **Docs.** Add a row to the component table in `kit/README.md`.
6. **Check.**
   - `make verify` passes.
   - Look at it: Simulator (`make ios`), emulator (install the APK), and `kit/index.html` at 390 px.
   - Brand rules hold: wood only where clothes are shown, text on cream, tap target 44, sentence case.
7. If this is a design decision, add a dated line to `docs/decisions.md`.
