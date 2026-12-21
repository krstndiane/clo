---
name: new-prototype
description: Make a new CLO HTML prototype. Use when asked to prototype, mock up or try a screen or flow in the browser.
---

# New prototype

1. Name it `prototypes/<name>-YYYY-MM-DD.html` with today's date. Never overwrite an older prototype; copy it to a new dated file instead.
2. One standalone, offline file. Inline CSS and JS. Copy the `:root` block from `kit/tokens.css` into a `<style>` tag, and reuse the `.wood`, `.light`, `.cabinet`, `.rail`, `.shelf`, `.btn`, `.chip` and `.toast` rules from `kit/index.html`.
3. Design for a 390 × 844 phone with bottom tabs (Today, Closet, Add, Community, You).
4. Copy follows `docs/brand.md`: short, friendly, sentence case, no style judgement or shopping push.
5. Do not use the garment cutouts in public files; their rights are unconfirmed.
6. Check it at 360, 390 and 430 px. Write what passed and what is untested in `prototypes/<name>-YYYY-MM-DD.report.md`.
7. Add a line to `docs/product.md` (prototype status) and, for any decision, `docs/decisions.md`.
