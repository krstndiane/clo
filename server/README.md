# CLO server

One Neon Function between the phone and Neon. The phone signs in with Neon Auth, then sends its token here on every call.

| Route | Does |
|---|---|
| `GET /me` | The signed-in user |
| `DELETE /me` | Deletes their photos, then their account |
| `PUT /photos/:id`, `GET /photos/:id` | A link to upload or read one photo. Works for 5 minutes |

`src/app.ts` has the routes and the rules, `src/index.ts` connects them to Neon, `neon.ts` says what the project has.

```sh
npm install
npm run check && npm test
NEON_AUTH_URL=... NEON_API_URL=... npm test   # also runs two throwaway accounts against the live server
neon deploy --project-id <id> --branch main --no-env-pull
```

The app needs two addresses in `app/Config.xcconfig`: the `base_url` from `neon neon-auth status` and the address `neon deploy` prints.

Keep email and password on in Neon Auth: turning it off also turns off emailed codes.
