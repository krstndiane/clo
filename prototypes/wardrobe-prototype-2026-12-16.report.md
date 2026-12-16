# CLO private wardrobe prototype

Deliverable: `/Users/ed3n/Downloads/CLO-Wardrobe-Prototype-20261216-7cfa236c.html` (about 1.2 MB). Created exclusively as a new file; no existing Downloads file was overwritten. All authoring took place in `/tmp/clo-prototype.eQFq1y`, outside bot home, without a repository. Nothing was published or sent externally.

The standalone file embeds DM Sans with its SIL Open Font License, nine garment PNG cutouts from the supplied CLO App Design HTML, and procedural cabinet grain, lighting, brass rail, wooden hangers and shelves. The garment source/rights remain unconfirmed; provenance is disclosed in Product vision. No Mobbin references were used or requested. All four PDF pages were extracted, rendered and visually reviewed, including Welcome, Today, My closet and Add an item mockups.

Implemented: Welcome with sample and empty starts; Today with fixed Manila heat/rain scenarios and practical reasons; individually movable garment elements with pointer, touch and arrow-key movement; one kept piece with shuffle of the others; swap; Wear with Undo; separate saved looks and revisit/remove; closet category filters; local PNG/JPEG/WebP import; manual editable name, category, color and warmth; edit/delete; missing-category states; browser persistence and reset with confirmation; separate accessible Product vision view. No account, remote upload, runtime dependency or network request is required.

Product vision includes the Filipino student/commute/campus-rule hypothesis, a sample-versus-own-three first-outfit experiment, keep-my-jeans repeat-use hypothesis, exact PDF A/B messages with a switch, interview questions, proposed observable pilot gates, privacy and asset-rights work, manual weather fallback direction, tag correction, and features that can wait. These are proposals, not invented research findings.

QA: 28 browser assertions pass in Chromium, covering the real flows above, keyboard/pointer/touch movement, local image import, reload persistence, edit/delete, first outfit from three local pieces, and reset. Zero JavaScript errors and zero remote HTTP(S) requests during the interaction run. Additional layout checks found no horizontal overflow at 320, 390, 768, 1280 and 1440 px widths. At 390 × 844, the Wear button ends at y=773.5 and the bottom navigation begins at y=780.8, so primary actions are initially visible. Visual review led to fixes for welcome garment positioning, item editing, hanger shape, title spacing and mobile action order. Browser QA used standalone Playwright because the in-app browser reported no available browser; the full checked file is identical to the Downloads deliverable.

Recommended attachments:

- `/tmp/clo-prototype.eQFq1y/desktop-today.png`
- `/tmp/clo-prototype.eQFq1y/mobile-today-viewport.png`
- `/tmp/clo-prototype.eQFq1y/desktop-welcome.png`
- `/tmp/clo-prototype.eQFq1y/mobile-closet.png`
- `/tmp/clo-prototype.eQFq1y/mobile-add-preview.png`
- `/tmp/clo-prototype.eQFq1y/desktop-product-vision.png`

Other evidence: `/tmp/clo-prototype.eQFq1y/QA-report.json`, `qa.cjs`, all four `brand-1.png` through `brand-4.png`, and full-page mobile screens in the same scratch directory. Full-page screenshots show fixed bottom navigation at the initial viewport position; use the viewport screenshot for the primary mobile preview.

Limits: This is a private design/interaction prototype, not production recommendation software. It cycles category combinations; demo weather does not fetch a forecast. User photo backgrounds are retained, and tags are manual. Asset cutouts retain the supplied white outline and source resolution. Local storage can fail or fill, and file-origin persistence depends on browser behavior; moving the file or clearing browser data can lose access to the saved closet. No cross-device sync or export is implemented. A photo up to 6 MB can exceed a browser quota after encoding; the prototype shows a storage warning and still works for the current session. Hardware mobile devices and Safari were not tested; phone interaction was touch-emulated Chromium. No interviews or pilot results have been collected.

Suggested next discussion: sample-first versus own-three onboarding; which campus-rule inputs are necessary; how long to retain a kept piece; the smallest weather hint students trust. Confirm asset rights and then test first-outfit acceptance before extending the feature set.
