import { Hono } from 'hono'
import { HTTPException } from 'hono/http-exception'
import { type Env, signedIn } from './auth.ts'
import { closet } from './closet.ts'
import { inTurn } from './db.ts'
import * as storage from './storage.ts'

const app = new Hono<Env>()

app.onError((e, c) => {
  if (e instanceof HTTPException) return c.json({ error: 'unauthorized' }, e.status)
  console.error(e)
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
app.use(signedIn)

app.get('/me', (c) => c.json({ id: c.var.userId, email: c.var.email }))

// Photos first: once the account is gone, nobody can ask for this again.
app.delete('/me', async (c) => {
  await inTurn(c.var.userId, async (db) => {
    await storage.removeAll(`${c.var.userId}/`)
    await db.query('delete from neon_auth."user" where id = $1', [c.var.userId])
  })
  return c.body(null, 204)
})

app.route('/', closet)

export default app
