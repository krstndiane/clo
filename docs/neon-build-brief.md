# Build brief: server, backup, sign-in buttons, Community (2026-12-31)

**Status, 2026-12-31:** steps 2, 3, 5, 6 and 7 are built. Step 4 has Google, in test builds only. Community is switched off on the server for everyone but reviewers. What is left is under "Before launch" and "Needs Gerald".

The instructions for building steps 2 to 8. It refines `docs/neon-plan.md` and `docs/community-plan.md`; where they differ, this wins. Codex Sol 6.2 and Gemini Neon reviewed it before anything was built; what they changed is marked [C] and [G].

## What is already true

- Sign-in with an emailed code works from the iPhone app against Neon's managed auth (PR 20). The session is a cookie; the app swaps it for a 15-minute token.
- `server/` is one Neon Function (Hono, Node 24). It checks the token and that the account still exists, on every call. Routes: `GET /me`, `DELETE /me`, `GET|PUT /photos/:id`.
- No real users yet, so tables can still change freely. That ends at launch.
- Free plan: 1 GB database, 5 GB photos, 5 GB going out a month (then everything stops), 10 branches.

## Rules for every step

1. One small PR per step, on top of the one before. `main` is merged in first.
2. The phone is never trusted. The user id comes from the token, never from a path, body or query.
3. Every route gets a test that user A can't read, change or delete user B's data, run against a real database, plus one with no token.
4. CLO works with no account and offline, as now. A failed upload never blocks or loses anything on the phone.
5. No secret, key, email address or connection string in the repo, a PR or a log. The repo is public.
6. Reuse before adding. No new dependency where the platform does it. Copy follows `docs/brand.md`.
7. `make verify` and the server tests pass, and changed screens are looked at in the Simulator, before a PR opens.

## Step 2. Server and database

**A test copy.** A Neon branch `test` with its own database, sign-in, photos and function. Tests that write run there. A second function there, `mailbox`, catches emailed codes so tests can sign in like a person does. `main` is what the app uses.

**Closet: one record per person, not five tables.**

    closets(user_id uuid primary key -> neon_auth.user on delete cascade,
            revision int, format int, write_id uuid, data jsonb, updated_at timestamptz)
    photos(user_id -> neon_auth.user on delete cascade, name text, bytes int, used_at timestamptz,
           primary key (user_id, name))

`data` holds `items, looks, plans, clashes, wears`: everything the phone has except photos. One row saves or fails as a whole, so a dropped connection can't leave half a closet.

- `GET /closet` returns `{ revision, format, writeId, data }`, or 404.
- `PUT /closet` takes `{ baseRevision, format, writeId, data }`. A first save has `baseRevision: 0` and only works if there is no closet yet. If the stored revision differs, it answers 409 with the current revision and `writeId`, and changes nothing.
- **Lost replies [C, G].** Sending the same `writeId` again answers with the saved revision instead of 409.
- **Older apps [C, G].** A save with a lower `format` than the stored one is refused, always.
- Every photo it names must already be there. If not, it answers 422 with the missing names.
- Bodies over 2 MB are refused before they are parsed. At most 2,000 items.

**Photos go through the server [C, G].** Signed upload links can't be trusted for size or type here, and keep working after an account is deleted. `PUT /photos/:name` takes the photo itself, at most 400 KB. The server checks that it is a JPEG of the right shape and that its SHA-256 matches the name, so a photo never changes under its name. 300 MB a person.

- `POST /photos/links` returns 5-minute reading links for up to 100 of the caller's own photos.
- Saving, uploading and deleting for one person take turns (a database lock), so none of them can undo another.
- After a save, photos the closet no longer names and nobody touched for 7 days are removed.
- `DELETE /me` removes photos, then the account, inside that same turn.

**Password sign-up: no block needed.** Both reviewers and I expected a takeover: register someone's address with a password, wait for them to join. Tested on the test copy: when the real owner signs in with a code, Neon drops the password and signs the other person out. A trigger isn't allowed on Neon's tables, and its sign-up switch and hook would block new people. What stays possible is a token made earlier, for up to 15 minutes. So the server refuses any token made before the address was confirmed, and any account whose address isn't. A test keeps watch.

**Schema changes** are numbered SQL files in `server/migrations/`, applied by one small script that records what ran.

## Step 3. iPhone backup

- Rewrite the backup half of `Cloud.swift` on these routes. Remove the Supabase package, its config keys and `supabase/`.
- Photos: a copy scaled to 800 px on the long side. Real cutouts measured 600 to 770 KB as PNG, so a photo is one JPEG with the picture on top and its outline below: about 70 KB, and readable by both kinds of phone. CLO's own pieces are saved by their asset name, not their display name, which people can change.
- **Whose closet is this [C, G].** The phone remembers the account and revision its closet came from. It backs up by itself only to that account. Signing in with another account, or getting a 409, asks: bring the account's closet here, or replace it with this phone's. Nothing is sent before an answer.
- Every backup or restore belongs to one sign-in. If the person signs out or switches meanwhile, it stops before it writes anything.
- One at a time. Order: upload missing photos, then `PUT /closet`. The phone notes the `writeId` first, so an app killed before the reply recognises its own save later.
- When: after sign-in, when the app goes to the background (with iOS background time), when it opens with unsaved changes, and from the Backup row. Photos wait for Wi-Fi unless the person taps the row.
- Restore downloads everything, then replaces the phone's closet in one save. Never a mix of two closets.
- "Delete everything on this phone" forgets the revision too, so an empty closet can't replace the backup.
- Done when: a closet with looks, plans, skipped pairs and diary survives delete and restore, apart from the smaller photos, and tests cover two phones, two accounts on one phone, a lost reply and a kill halfway.

## Step 4. Google, then Apple

- Neon runs Google's page in the system sheet. It ends at `GET /signed-in` on our server, which sends the phone back to the app with a one-time code. The code only works with the cookie the app got when it started, so another app can't use it. No Google SDK.
- The first plan, sending Google's ID token to Neon, doesn't work: Neon ignores the token and always starts its own web login. Tried on a real iPhone.
- CLO has its own Google Cloud project with one web client. Its secret lives only in Neon. Our server's address has to be a trusted domain in Neon Auth, on each branch.
- Same confirmed email means the same account, by code or by Google. Test both orders.
- Apple needs the paid developer account. The Google button stays hidden in release builds until Apple is there too (App Store rule 4.8). Deleting an account must then also revoke Apple's token.

## Step 5. Community on iPhone

    profiles(user_id pk -> user cascade, username unique, named_at, terms_at, created_at)
    posts(id, user_id -> profiles cascade, caption <= 200, image, created_at, approved_at, hidden_at, reviewed_at, deleted_at)
    likes(post_id, user_id, primary key both)
    reports(post_id, user_id, reason, counts bool, created_at, reviewed_at, primary key post_id + user_id)
    blocks(user_id, blocked_id, created_at, primary key both)
    bans(email_hash primary key, created_at)      -- outlives the account

- **One rule for who sees a post [C, G]**, one SQL function, used by the feed, pictures, likes and reports: approved, not hidden, not deleted, no block either way. Your own posts and reviewers are the exceptions.
- **Pictures are private too [C]**, served by five-minute links behind that rule. JPEG, at most 720 px and 150 KB, checked by the server. The app caches them by post, so a picture is downloaded once. Sharing sends the picture, never a link.
- The feed says only whether you liked a post. Never counts, never who. Pages of 20.
- Files to delete go on a list in the same step that stops using them, so none are left behind if storage fails.
- 10 posts a day, deleted ones included. Usernames change once a week.
- Any signed-in person can post. Remove the Premium gate and its website line in the same PR.
- An "Unblock" list under You > Settings > Account and privacy.
- The whole of Community also has a switch on the server, off until launch, so hiding the tab isn't the only lock [C].

## Step 6. Safety

- **Rules first [G].** Before entering Community, people accept short rules that say abuse isn't tolerated: be kind, only your own clothes, no photos of people.
- **A person's first post waits for a reviewer [C, G].** Text can be filtered; pictures can't, for free. Later posts go up at once.
- Word filter on the server, English and Filipino. Whole words in captions, any part of a username. One short list, to keep clothing words safe.
- 3 different reporters hide a post. Accounts less than a day old don't count toward 3, decided when they report. A failed report says so.
- Reviewing: a screen in the app, shown only to reviewers, listing reports, waiting posts and blocks. The server decides who is a reviewer. Approve, remove, or remove and ban. Keeping a post settles its old reports. Reporters are never named.
- A ban covers Community, not the person's own closet backup. It holds if they delete the account and come back with the same address.
- Emails for new reports need our own sender (step 8).

## Step 7. Android

Same server and rules. Plain `HttpURLConnection`, no new library unless Google sign-in needs Credential Manager. Order: emailed code, backup and restore, then Community. A closet backed up on one kind of phone restores on the other; a shared sample file in both test suites proves the format.

## Step 8. Before launch

- [ ] Our own email sender and domain. Neon's shared one is for testing and slows down when many people sign in from one place, like a campus.
- [ ] Emails to the reviewer for new reports. Until then the count is under You > Settings > Review posts.
- [ ] CLO's own Google key in Neon. Then the button can show on Android.
- [ ] Sign in with Apple. Then both buttons can show on the iPhone.
- [ ] A contact address, in the app, on the website and on Google's sign-in page.
- [ ] The privacy policy, from `docs/privacy-draft.md`, on the website.
- [ ] Publish the website: it still says posting is Premium.
- [ ] A full delete and restore on a real iPhone and a real Android phone, and on mobile data.
- [ ] Signing in with a code and with Google for the same address gives the same account.
- [ ] Move post pictures to Cloudflare R2 if they threaten the 5 GB [G]. `npm run usage` in `server/` shows how much is gone.
- [x] Localhost is off in the real sign-in.

## Needs Gerald

The paid Apple account, a domain and email sender, a contact address for CLO, the Google secret, and the word to turn Community on.
