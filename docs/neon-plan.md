# Neon backend: plan (2026-12-30)

Neon replaces Supabase, which was written but never connected. No user data has to move. One free Neon project covers sign-in, data, photos and the server.

| Need | Neon service | Free each month |
|---|---|---|
| Sign-in by email code | Managed Better Auth | 60,000 active users |
| Closet, looks, plans, diary | Postgres | 1 GB, 100 compute hours |
| Photos | Object Storage | 5 GB |
| The server between them | Functions | 1 million calls, 10 active hours |
| Data going out | all of the above | 5 GB, then the project stops until next month |

Region: Singapore (`aws-ap-southeast-1`), the closest one that has all four.

## How it differs from the Supabase version

- The phone talks to one server function, never to the database. The function checks the signed-in user on every call. Row-level rules in `supabase/schema.sql` become checks in that function, each with a test.
- Neon storage has no per-user rules. The function hands out links that work for one photo for a few minutes.
- Neon has no iPhone or Android kit, so both apps call its web address directly. Neon's docs cover this for scripts, not for phone apps, so phase 1 proves it first.
- Neon has no "delete my account" call for users, and Apple requires one. The function has to do it.

## Where photos live

The phone keeps the main copy of every photo, signed in or not, and works offline. Neon holds a smaller copy for people who sign in. It uploads in the background on Wi-Fi, only what changed. Starter pieces ship with the app, so they are never uploaded. A person who isn't signed in sends nothing.

## Phases

Each phase is its own PR and leaves the app working. Without keys, CLO still runs with no account, as it does now.

1. **Prove it.** Create the project. Sign in with an emailed code from the iPhone app and an Android build, stay signed in after a restart, upload and read one photo, delete the account. If sign-in fails, run open-source Better Auth inside our own function instead. It is free too.
2. **Server and database.** Tables (including the wear diary), the function, private and public photo buckets. Tests: user A can't read, change or delete anything of user B's.
3. **iPhone sign-in and backup.** Rewrite `Cloud.swift`, keep its functions so the screens barely change. Upload smaller copies of photos. Restore is all or nothing, as now. Remove the Supabase package.
4. **Android sign-in and backup.** Same server, so a closet can move between iPhone and Android.
5. **Community.** Posts, likes, reports and blocks on iPhone. Needs someone to check reports, so it can wait until after launch.
6. **Before launch.** Our own email sender, privacy policy, usage alerts, a full delete-and-restore test on real phones, code review.

## Limits to watch

- Cutouts are PNGs up to 1000 px. Smaller copies have to go to the cloud or 5 GB fills quickly.
- Backup needs little data going out. Community needs a lot, so it is the first thing likely to pass the free 5 GB.
- Neon's shared email sender is for testing and is rate-limited. Launch needs our own.
- Secrets stay in Neon and in gitignored files. The repo is public.

## Order with the rest

The wear diary ships first, because January can't be rebuilt later. It is stored on the phone and doesn't need Neon. Phase 3 then backs it up.
