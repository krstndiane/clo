import { Hono } from 'hono'
import { HTTPException } from 'hono/http-exception'
import { type Env, signedIn } from './auth.ts'
import { closet } from './closet.ts'
import { community } from './community.ts'
import { inTurn } from './db.ts'
import * as storage from './storage.ts'

const app = new Hono<Env>()

app.onError((e, c) => {
  if (e instanceof HTTPException) return c.json({ error: 'unauthorized' }, e.status)
  // Database errors can quote the closet they choked on.
  console.error(c.req.method, e.name, (e as { code?: string }).code ?? e.message)
  return c.json({ error: 'server error' }, 500)
})
// Neon stalls the connection if we answer before reading the upload. Past 10 MB, let it.
app.use(async (c, next) => {
  await next()
  const { body, bodyUsed } = c.req.raw
  if (!body || bodyUsed || body.locked) return
  let bytes = 0
  for await (const chunk of body) if ((bytes += chunk.length) > 10 * 1024 * 1024) break
})

// Where Neon's Google page ends. Sends the phone back to the app with the one-time code, and nothing else.
app.get('/signed-in', (c) => {
  const code = c.req.query('neon_auth_session_verifier')
  return c.redirect(`app.clo.signin://done?${new URLSearchParams(code ? { code } : { error: 'failed' })}`)
})

app.use(signedIn)

app.get('/me', (c) => c.json({ id: c.var.userId, email: c.var.email }))

// If storage fails halfway, the account is left empty but whole, and asking again finishes the job.
app.delete('/me', async (c) => {
  await inTurn(c.var.userId, async (db) => {
    await db.query('delete from closets where user_id = $1', [c.var.userId])
    await db.query('delete from photos where user_id = $1', [c.var.userId])
  })
  await inTurn(c.var.userId, async (db) => {
    const posts = await db.query('select image from posts where user_id = $1', [c.var.userId])
    await storage.remove(posts.rows.map((r) => r.image))
    await storage.removeAll(`${c.var.userId}/`)
    await db.query('delete from neon_auth."user" where id = $1', [c.var.userId])
  })
  return c.body(null, 204)
})

app.route('/', closet)
app.route('/', community)

export default app
