# CLO website intro: design

Status: proposed, 2027-01-02. Built and tried as a standalone prototype. **Not in `website/` yet.**

## For the agent

- The working code is `clo-intro.js` plus a `wardrobe/` folder of 60 `.webp` files, delivered to Diane as `clo-intro.zip`. It is **not in this branch**. Ask her for the zip and integrate that file. Do not rewrite the animation from this document.
- This document says what the intro should do, and what to protect when changing it.
- Read `AGENTS.md` and `docs/brand.md` first.

## Idea

"I don't know what to wear" becomes a closet that sorts itself out. Clothes are thrown into a heap, rise onto hangers, and are swept aside to show the landing page. Mood: warm, calm, natural. Nothing exaggerated.

## Timeline

The visitor does not need to do anything. About 13 seconds in total.

| Step | What happens | Feel |
|---|---|---|
| 1. Throw | Clothes fly in from the sides and top and pile into a soft-peaked mountain. Headline: "Nothing to wear?" Throws start slow and speed up. | Messy, busy |
| 2. Hang | The wooden wardrobe wipes in with a warm light strip and brass rails. Pieces glide from the heap onto hangers, top of the heap first. Shoes slide up below. | Smooth, no bounce |
| 3. Pause | 1.5 s on the finished closet. | Still |
| 4. Sweep | An unseen hand makes one stroke, right to left. Hangers push along the rail, bunch up and turn edge-on. | Like rifling through a real closet |
| 5. Open | The back of the wardrobe slides apart, the top rail becomes the brass strip of the page header, and the landing page is revealed. | Arrival |

## Motion rules

Decided from feedback. Keep these.

- The clothes are swept by a hand along the rail. No scratch-card or eraser effect.
- The sweep plays by itself. No button, hint pill or drag.
- Hanging up is smooth: no hop, no overshoot, little spin, and cloth comes to rest.
- Every hanging piece is different. Nothing repeats on the rails.

## Values (`clo-intro.js`)

| Setting | Value |
|---|---|
| `WAIT`, pause before the sweep | 1.5 s |
| `STROKE`, length of the sweep | 1.2 s |
| `FLY`, heap to hanger, per piece | 1.6 s |
| Easing for the lift | `glide` (smootherstep) |
| Cloth damping per step: flying / settling / sweeping | 0.965 / 0.95 / 0.985 |
| Rail lag behind the hand | a different value per rail, so rails don't move as one |

## Layout

| | Phone (width / height under 0.8) | Wider |
|---|---|---|
| Rails | 3 | 2 |
| Pieces per rail | 12 | 12 to 25, by width |
| Pieces shown | 36 | up to 50 |
| Shoe pairs | at least 4 | up to 9 |

The headline is on two lines when the screen is taller than it is wide. Design for 390 x 844 first.

## Look

- Colours from `docs/brand.md`: walnut `#4A2F1F`, cream `#F7F1E7`, light oak inside, walnut panel edges, brass rails.
- DM Sans 600 for the headline.
- Garments are recut and re-dyed from the website's sample pieces. They are not photos of real clothes. Never swap in the team mockup cutouts in `prototypes/`.

## How it is built

- One plain script, no framework. three.js 0.180.0 loads from jsdelivr.
- Each garment is a cloth grid cut to the photo's outline and simulated with Verlet particles.
- The room, wood and sliding back are one shader. It draws on a full-screen canvas above the page, so the page underneath is the real one.

## Behaviour

| Case | Result |
|---|---|
| Tap, click, Esc or Enter | Jumps ahead to the page |
| Reduced motion | No intro |
| Script, three.js or images fail, or are not ready in 9 s | No intro, page shows |
| `data-once` on the script tag | Plays once per browser session |

Events on `window`: `clo:ready` (all hung up), `clo:open` (page revealed). API: `CLOIntro.play()`, `CLOIntro.skip()`. Tests can set `window.CLO_MANUAL` and drive the clock with `CLOIntro._stage.run(seconds)`.

## Adding it to the website

1. Put `clo-intro.js` and `wardrobe/` in `website/`.
2. Add `<script src="clo-intro.js" data-once></script>` as the last line inside `<head>` of `website/index.html`.
3. Update the `website` target in the `Makefile`. It copies only `lookbook.js`, top-level `.webp` and `.png`, so the new script and folder would be missing from `dist/`:

       cp website/clo-intro.js dist/
       cp -r website/wardrobe dist/

4. Run `make website`, serve `dist/`, and check it at 390 px and on desktop. Do not run `make deploy` without Diane's go-ahead.
5. If the intro ships, add a line to `docs/decisions.md`.

## Check before shipping

- [ ] Watched on a real phone: smooth, and no hitch during the heap. So far it has only run in a simulated browser.
- [ ] A link to `#studio` still lands on the closet after the intro.
- [ ] The header and hero line up when the back slides open.
- [ ] Wardrobe images (about 1 MB) and three.js are acceptable on mobile data.

## Open points

- The script has hex colours written in it. The repo rule is to use tokens from `kit/tokens.json`.
- The headline could be Taglish, such as "Wala akong masuot".
- Whether returning visitors see it at all, or only first-time ones.
