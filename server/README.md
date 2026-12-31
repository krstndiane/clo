# CLO server

One Neon Function between the phone and Neon. The phone signs in with Neon Auth, then sends its token here on every call. The plan is in `docs/neon-build-brief.md`.

| Route | Does |
|---|---|
| `GET /signed-in` | Where Google's page ends. Sends the phone back to the app |
| `GET /me`, `DELETE /me` | The signed-in person. Deleting takes their photos, closet and account |
| `GET /closet`, `PUT /closet` | The whole closet as one record. A save names the revision it started from, and gets 409 if another phone saved since |
| `PUT /photos/:name` | One photo, at most 400 KB: a JPEG with the picture on top and its outline below. The name holds the item id and the start of the picture's SHA-256 |
| `POST /photos/links` | Reading links for the caller's own photos. They work for 5 minutes |
| `GET /community` | Whether it is open, and where this person stands |
| `/posts`, `/users/:id/block`, `/me/username`, `/me/blocks` | The feed, posting, likes, reports, blocks |
| `/review` | Reviewers only: first posts and reported ones |

Community is off until `switches.community` is turned on in the database. Reviewers can use it before that; they are the rows in `reviewers`. Both are changed by hand:

```sql
update switches set is_on = true where name = 'community';
insert into reviewers select id from neon_auth."user" where email = '...';
```

`src/index.ts` is the app, `auth.ts` decides who is asking, `closet.ts` has the closet and photos, `community.ts` the posts, `words.ts` the word filter, `db.ts` makes one person's changes take turns. `neon.ts` says what the project has. `migrations/` holds the database changes, in order.

## Two copies

`main` is what the app uses. `test` is for tests: it has its own accounts, data and photos, and a second function, `mailbox`, that catches sign-in codes instead of emailing them.

```sh
npm install
npm run check
npm test                       # needs .env.test
```

`.env.test` holds `TEST_DATABASE_URL` and three addresses of the `test` branch: `NEON_AUTH_URL` (`neon neon-auth status --branch test`), `NEON_API_URL` and `MAILBOX_URL` (`neon functions get api` and `mailbox`, `--branch test`).

## Deploy

Test first, then `main`. Migrate before deploying.

```sh
DATABASE_URL="$(neon connection-string <branch> --project-id <id>)" npm run migrate
neon deploy --project-id <id> --branch <branch> --no-env-pull
neon functions deploy mailbox --src test/mailbox.ts --project-id <id> --branch test   # test only
```

## Free limits

Neon's free plan has no alert, so check: `neon api /projects/<id> | npm run -s usage`. Photo storage (5 GB) is only in the Neon Console.

## Google

Once per branch: trust the server's address, then add the web client from CLO's Google Cloud project. Its return address is `<NEON_AUTH_URL>/callback/google`.

```sh
neon neon-auth domain add <NEON_API_URL> --project-id <id> --branch <branch>
read -rs "SECRET?Google client secret: "
neon neon-auth oauth-provider update --provider-id google --oauth-client-id <client id> --oauth-client-secret "$SECRET" --project-id <id> --branch <branch>
```

Keep email and password on in Neon Auth: turning it off also turns off emailed codes. The app never uses passwords, and `auth.ts` ignores accounts whose address isn't confirmed.
