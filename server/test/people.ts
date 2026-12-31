import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'

const { NEON_AUTH_URL: auth, NEON_API_URL: api, MAILBOX_URL: mailbox } = process.env
if (!auth || !api || !mailbox) throw new Error('Set NEON_AUTH_URL, NEON_API_URL and MAILBOX_URL to the test branch. See README.')

export type Person = Awaited<ReturnType<typeof signIn>>

export const newAddress = (name = 'someone') => `${name}-${randomUUID()}@example.com`

export async function authPost(path: string, body: object, cookie?: string) {
  const send = () => fetch(auth + path, {
    method: 'POST',
    headers: { 'content-type': 'application/json', origin: new URL(auth!).origin, ...(cookie && { cookie }) },
    body: JSON.stringify(body),
  })
  let res = await send()
  // Neon slows down one address that signs in many people. Tests do.
  for (let i = 0; res.status === 429 && i < 25; i++) {
    await new Promise((r) => setTimeout(r, 3000))
    res = await send()
  }
  return { status: res.status, cookie: res.headers.getSetCookie().map((c) => c.split(';')[0]).join('; ') }
}

export async function tokenFor(cookie: string) {
  const res = await fetch(`${auth}/token`, { headers: { cookie } })
  return res.ok ? ((await res.json()) as { token: string }).token : null
}

export function callAs(token: string | null) {
  return (method: string, path: string, body?: unknown) =>
    fetch(api + path, {
      method,
      headers: { ...(token && { authorization: `Bearer ${token}` }) },
      body: body === undefined || body instanceof Uint8Array ? (body as BodyInit) : JSON.stringify(body),
    })
}

async function codeFor(email: string) {
  for (let i = 0; i < 20; i++) {
    const res = await fetch(`${mailbox}?email=${encodeURIComponent(email)}`)
    if (res.ok) return res.text()
    await new Promise((r) => setTimeout(r, 250))
  }
  throw new Error(`No code arrived for ${email}`)
}

/** Signs in the way a person does: ask for a code, read it, type it. */
export async function signIn(email = newAddress()) {
  assert.equal((await authPost('/email-otp/send-verification-otp', { email, type: 'sign-in' })).status, 200)
  const otp = await codeFor(email)
  const { status, cookie } = await authPost('/sign-in/email-otp', { email, otp })
  assert.equal(status, 200)
  const token = await tokenFor(cookie)
  const call = callAs(token)
  const me = (await (await call('GET', '/me')).json()) as { id: string }
  return { email, cookie, token, call, id: me.id }
}
