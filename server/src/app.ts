import { Hono } from 'hono'

export type User = { id: string; email: string }

export type Deps = {
  /** The signed-in user, or null for a bad token or a deleted account. */
  user(token: string): Promise<User | null>
  photos: {
    putURL(key: string): Promise<string>
    getURL(key: string): Promise<string>
    deleteAll(prefix: string): Promise<void>
  }
  deleteUser(id: string): Promise<void>
}

const uuid = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/

export function createApp(deps: Deps) {
  const app = new Hono<{ Variables: { user: User } }>()

  app.use(async (c, next) => {
    const token = c.req.header('authorization')?.match(/^Bearer (.+)$/i)?.[1]
    const user = token ? await deps.user(token) : null
    if (!user) return c.json({ error: 'unauthorized' }, 401)
    c.set('user', user)
    await next()
  })

  app.get('/me', (c) => c.json(c.var.user))

  // Photos first: once the user is gone, nobody can ask for this again.
  app.delete('/me', async (c) => {
    await deps.photos.deleteAll(`${c.var.user.id}/`)
    await deps.deleteUser(c.var.user.id)
    return c.body(null, 204)
  })

  // The key always starts with the caller's own id, so no request can name another person's photo.
  app.on(['GET', 'PUT'], '/photos/:id', async (c) => {
    const id = c.req.param('id').toLowerCase()
    if (!uuid.test(id)) return c.json({ error: 'bad id' }, 400)
    const key = `${c.var.user.id}/${id}`
    const url = await (c.req.method === 'PUT' ? deps.photos.putURL(key) : deps.photos.getURL(key))
    return c.json({ url })
  })

  return app
}
