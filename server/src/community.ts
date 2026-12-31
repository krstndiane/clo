import { randomUUID } from 'node:crypto'
import { type Context, Hono } from 'hono'
import { bodyLimit } from 'hono/body-limit'
import { HTTPException } from 'hono/http-exception'
import type { PoolClient } from 'pg'
import type { Env } from './auth.ts'
import { inTurn, pool } from './db.ts'
import { addressHash } from './hash.ts'
import { jpegSize } from './jpeg.ts'
import * as storage from './storage.ts'
import { claim, discard, emptyTrash, expect } from './trash.ts'
import { hasBadWord, isBadName } from './words.ts'

const uuid = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/
const pageSize = 20
const limits = { posts: 10, reports: 30 }
const toHide = 3

type Db = Pick<PoolClient, 'query'>
type Vars = Env['Variables'] & { reviewer: boolean; named: boolean }
type C = Context<{ Variables: Vars }>

/** Again, inside the person's turn: a ban or the switch may have come while the request waited. */
async function stillIn(db: Db, c: C) {
  const { rows } = await db.query("select is_on from switches where name = 'community'")
  return (rows[0].is_on || c.var.reviewer) && !(await isBanned(db, c.var.email))
}

const isBanned = async (db: Db, email: string) => !!(await db.query('select from bans where email_hash = $1', [addressHash(email)])).rowCount

export const community = new Hono<{ Variables: Vars }>()

/** Where this person stands. The app asks before showing anything. */
community.get('/community', async (c) => {
  const { userId, email } = c.var
  const { rows } = await pool.query(
    `select (select is_on from switches where name = 'community') as open, exists (select from reviewers where user_id = $1) as reviewer,
       username, terms_at is not null as agreed from (select 1) one left join profiles on user_id = $1`, [userId])
  const { open, reviewer, username, agreed } = rows[0]
  const banned = await isBanned(pool, email)
  const waiting = reviewer && !banned ? (await pool.query(`select count(*)::int as n from (${needsReview}) p`)).rows[0].n : 0
  return c.json({ open: open || reviewer, reviewer, username, agreed, banned, waiting })
})

/** Everything below: the switch is on, not banned, agreed to the rules. */
async function enter(c: C, next: () => Promise<void>) {
  const { rows } = await pool.query(
    `select (select is_on from switches where name = 'community') as open, exists (select from reviewers where user_id = $1) as reviewer,
       username is not null as named, terms_at is not null as agreed from (select 1) one left join profiles on user_id = $1`, [c.var.userId])
  const me = rows[0]
  if (!me.open && !me.reviewer) return c.json({ error: 'closed' }, 403)
  if (await isBanned(pool, c.var.email)) return c.json({ error: 'banned' }, 403)
  if (!me.agreed && c.req.path !== '/community/terms') return c.json({ error: 'terms' }, 403)
  c.set('reviewer', me.reviewer)
  c.set('named', me.named)
  await next()
}
for (const path of ['/community/*', '/me/username', '/me/blocks', '/posts', '/posts/*', '/users/*', '/review', '/review/*']) community.use(path, enter)
for (const path of ['/posts/:id', '/posts/:id/*', '/users/:id/*', '/review/:id']) {
  community.use(path, async (c, next) => (uuid.test(c.req.param('id')!) ? next() : c.json({ error: 'not found' }, 404)))
}

const json = async (c: C) => ((await c.req.json().catch(() => null)) ?? {}) as Record<string, unknown>
const small = bodyLimit({ maxSize: 16 * 1024, onError: (c) => c.json({ error: 'too big' }, 413) })

community.put('/community/terms', async (c) => {
  await pool.query(
    'insert into profiles (user_id, terms_at) values ($1, now()) on conflict (user_id) do update set terms_at = coalesce(profiles.terms_at, now())', [c.var.userId])
  return c.body(null, 204)
})

community.put('/me/username', small, async (c) => {
  const { username } = await json(c)
  if (typeof username !== 'string' || !/^[a-z0-9_.]{3,20}$/.test(username)) return c.json({ error: 'bad name' }, 400)
  if (isBadName(username)) return c.json({ error: 'not allowed' }, 422)
  try {
    const { rowCount } = await pool.query(
      `update profiles set username = $2, named_at = case when username = $2 then named_at else now() end
       where user_id = $1 and (username = $2 or named_at is null or named_at < now() - interval '7 days')`, [c.var.userId, username])
    return rowCount ? c.body(null, 204) : c.json({ error: 'too soon' }, 429)
  } catch (e) {
    if ((e as { code?: string }).code === '23505') return c.json({ error: 'taken' }, 409)
    throw e
  }
})

// MARK: posts

/** What the app sees. The picture's link lasts five minutes, about as long as a block takes to matter. Never how many likes, who liked, or that anyone reported. */
const columns = `p.id, p.caption, p.image, (extract(epoch from p.created_at) * 1000)::bigint::text as created, p.user_id as "authorId", a.username as author,
  p.user_id = $1 as mine, exists (select from likes l where l.post_id = p.id and l.user_id = $1) as liked,
  case when p.user_id <> $1 then null when p.hidden_at is not null then 'hidden' when p.approved_at is null then 'waiting' end as state`

const shown = ({ image, created, ...post }: Record<string, any>) =>
  storage.link(image).then((link) => ({ ...post, created: Number(created), image: link }))

community.get('/posts', async (c) => {
  const [at, id] = (c.req.query('before') ?? '').split('_')
  if (c.req.query('before') && (!uuid.test(id ?? '') || !/^\d{1,17}$/.test(at))) return c.json({ error: 'bad page' }, 400)
  const mine = c.req.query('mine') !== undefined
  // The page mark is in microseconds, which is all a timestamp has. Milliseconds would skip or repeat posts.
  const { rows } = await pool.query(
    `select ${columns}, (extract(epoch from p.created_at) * 1000000)::bigint::text as mark
     from ${mine ? '(select * from posts where user_id = $1 and deleted_at is null)' : 'visible_posts($1)'} p join profiles a on a.user_id = p.user_id
     where $2::bigint is null or (p.created_at, p.id) < (timestamptz 'epoch' + $2::bigint * interval '1 microsecond', $3::uuid)
     order by p.created_at desc, p.id desc limit $4`, [c.var.userId, at || null, id ?? null, pageSize])
  const last = rows.at(-1)
  return c.json({
    posts: await Promise.all(rows.map(({ mark, ...row }) => shown(row))),
    next: rows.length === pageSize ? `${last.mark}_${last.id}` : null,
  })
})

/** One post again, for a fresh picture link. */
community.get('/posts/:id', async (c) => {
  const { rows } = await pool.query(
    `select ${columns} from (select * from visible_posts($1) union select * from posts where user_id = $1 and deleted_at is null) p
     join profiles a on a.user_id = p.user_id where p.id = $2`, [c.var.userId, c.req.param('id')])
  return rows[0] ? c.json(await shown(rows[0])) : c.json({ error: 'not found' }, 404)
})

community.post('/posts', bodyLimit({ maxSize: 300 * 1024, onError: (c) => c.json({ error: 'too big' }, 413) }), async (c) => {
  const { userId } = c.var
  if (!c.var.named) return c.json({ error: 'username' }, 403)
  const { caption = '', image } = await json(c)
  if (typeof caption !== 'string' || [...caption].length > 200 || caption.includes('\0') || typeof image !== 'string') return c.json({ error: 'bad post' }, 400)
  if (hasBadWord(caption)) return c.json({ error: 'not allowed' }, 422)
  const bytes = Buffer.from(image, 'base64'), size = jpegSize(bytes)
  if (!size || size.width > 720 || size.height > 900 || bytes.length > 150 * 1024) return c.json({ error: 'bad picture' }, 400)

  // Before the upload too, so refused posts don't fill the storage.
  const early = await pool.query(`select count(*)::int as today from posts where user_id = $1 and created_at > now() - interval '1 day'`, [userId])
  if (early.rows[0].today >= limits.posts) return c.json({ error: 'enough for today' }, 429)

  const key = `posts/${randomUUID()}.jpg`
  await expect(key)
  await storage.put(key, bytes, 'image/jpeg')
  return inTurn(userId, async (db) => {
    if (!(await stillIn(db, c))) return c.json({ error: 'closed' }, 403)
    const { rows } = await db.query(
      `select count(*) filter (where created_at > now() - interval '1 day')::int as today, coalesce(bool_or(approved_at is not null), false) as trusted
       from posts where user_id = $1`, [userId])
    if (rows[0].today >= limits.posts) return c.json({ error: 'enough for today' }, 429)
    // A person's first post waits for a reviewer.
    const made = await db.query(
      'insert into posts (user_id, caption, image, approved_at) values ($1, $2, $3, case when $4 then now() end) returning id',
      [userId, caption.trim(), key, rows[0].trusted])
    await claim(db, key)
    return c.json({ id: made.rows[0].id, state: rows[0].trusted ? null : 'waiting' }, 201)
  })
})

/** A reported post keeps its picture until a reviewer has seen it. */
community.delete('/posts/:id', async (c) => {
  const found = await inTurn(c.var.userId, async (db) => {
    const { rows } = await db.query('select image from posts where id = $1 and user_id = $2 and deleted_at is null for update', [c.req.param('id'), c.var.userId])
    if (!rows[0]) return false
    await db.query('update posts set deleted_at = now() where id = $1', [c.req.param('id')])
    const open = await db.query('select from reports where post_id = $1 and settled_at is null', [c.req.param('id')])
    if (!open.rowCount) await discard(db, [rows[0].image])
    return true
  })
  await emptyTrash()
  return found ? c.body(null, 204) : c.json({ error: 'not found' }, 404)
})

community.put('/posts/:id/like', async (c) => {
  const { rowCount } = await pool.query(
    `insert into likes (post_id, user_id) select id, $2 from visible_posts($2) where id = $1
     on conflict (post_id, user_id) do update set post_id = excluded.post_id`, [c.req.param('id'), c.var.userId])
  return rowCount ? c.body(null, 204) : c.json({ error: 'not found' }, 404)
})

community.delete('/posts/:id/like', async (c) => {
  await pool.query('delete from likes where post_id = $1 and user_id = $2', [c.req.param('id'), c.var.userId])
  return c.body(null, 204)
})

community.post('/posts/:id/report', small, async (c) => {
  const { userId } = c.var, id = c.req.param('id')
  const { reason } = await json(c)
  if (typeof reason !== 'string' || !reason.trim() || [...reason].length > 200 || reason.includes('\0')) return c.json({ error: 'bad reason' }, 400)
  return inTurn(userId, async (db) => {
    if (!(await stillIn(db, c))) return c.json({ error: 'closed' }, 403)
    const today = await db.query(`select count(*)::int as n from reports where user_id = $1 and created_at > now() - interval '1 day'`, [userId])
    if (today.rows[0].n >= limits.reports) return c.json({ error: 'enough for today' }, 429)
    // Holds the post, so two last reports can't miss each other and it can't be deleted halfway through this one.
    await db.query('select from posts where id = $1 for update', [id])
    const post = await db.query('select from visible_posts($2) where id = $1 and user_id <> $2', [id, userId])
    if (!post.rowCount) return c.json({ error: 'not found' }, 404)
    await db.query(
      `insert into reports (post_id, user_id, reason, counts)
       select $1, $2, $3, "createdAt" < now() - interval '1 day' from neon_auth."user" where id = $2
       on conflict do nothing`, [id, userId, reason.trim()])
    await db.query(
      `update posts set hidden_at = now() where id = $1 and hidden_at is null
       and (select count(*) from reports where post_id = $1 and counts and settled_at is null) >= $2`, [id, toHide])
    return c.body(null, 204)
  })
})

// MARK: blocks

community.get('/me/blocks', async (c) => {
  const { rows } = await pool.query(
    'select b.blocked_id as id, username from blocks b join profiles p on p.user_id = b.blocked_id where b.user_id = $1 order by b.created_at desc', [c.var.userId])
  return c.json({ people: rows })
})

community.put('/users/:id/block', async (c) => {
  const id = c.req.param('id')
  if (id === c.var.userId) return c.json({ error: 'that is you' }, 400)
  const { rowCount } = await pool.query(
    `insert into blocks (user_id, blocked_id) select $1, user_id from profiles where user_id = $2
     on conflict (user_id, blocked_id) do update set user_id = excluded.user_id`, [c.var.userId, id])
  return rowCount ? c.body(null, 204) : c.json({ error: 'not found' }, 404)
})

community.delete('/users/:id/block', async (c) => {
  await pool.query('delete from blocks where user_id = $1 and blocked_id = $2', [c.var.userId, c.req.param('id')])
  return c.body(null, 204)
})

// MARK: review

/** First posts, hidden ones, and anything with an open report, even if its owner deleted it since. */
const needsReview = `select p.* from posts p where (p.deleted_at is null and (p.approved_at is null or p.hidden_at is not null))
  or exists (select from reports r where r.post_id = p.id and r.settled_at is null)`

const reviewers = async (c: C, next: () => Promise<void>) => (c.var.reviewer ? next() : c.json({ error: 'not found' }, 404))
community.use('/review', reviewers)
community.use('/review/*', reviewers)

community.get('/review', async (c) => {
  const { rows } = await pool.query(
    `select ${columns}, p.hidden_at is not null as hidden, p.deleted_at is not null as deleted,
       (select count(*)::int from blocks where blocked_id = p.user_id) as "blockedBy",
       (select coalesce(json_agg(reason order by created_at), '[]') from reports where post_id = p.id and settled_at is null) as reasons
     from (${needsReview}) p join profiles a on a.user_id = p.user_id order by p.hidden_at is null, p.created_at limit 50`, [c.var.userId])
  return c.json({ posts: await Promise.all(rows.map(shown)) })
})

community.post('/review/:id', small, async (c) => {
  const id = c.req.param('id'), { action } = await json(c)
  if (action !== 'keep' && action !== 'remove' && action !== 'ban') return c.json({ error: 'bad action' }, 400)
  const { rows } = await pool.query('select user_id from posts where id = $1', [id])
  if (!rows[0]) return c.json({ error: 'not found' }, 404)
  const author = rows[0].user_id as string
  if (action !== 'keep' && author === c.var.userId) return c.json({ error: 'that is you' }, 400)

  const done = await inTurn(author, async (db) => {
    const post = (await db.query('select image, deleted_at from posts where id = $1 for update', [id])).rows[0]
    if (!post) return
    await db.query('update reports set settled_at = now() where post_id = $1 and settled_at is null', [id])
    if (action === 'keep') {
      // Not if it was removed meanwhile, by its owner or another reviewer: that would earn the next post a free pass.
      if (post.deleted_at) await discard(db, [post.image])
      else await db.query('update posts set approved_at = coalesce(approved_at, now()), hidden_at = null where id = $1', [id])
      return
    }
    // Not approved any more, so it doesn't earn the next one a free pass.
    await db.query('update posts set approved_at = null, deleted_at = coalesce(deleted_at, now()) where id = $1', [id])
    if (action === 'remove') return void (await discard(db, [post.image]))
    const { rows: [{ email }] } = await db.query('select email from neon_auth."user" where id = $1', [author])
    await db.query('insert into bans (email_hash) values ($1) on conflict do nothing', [addressHash(email)])
    // Posts before their reports, the order everything else takes them in.
    const all = await db.query('update posts set approved_at = null, deleted_at = coalesce(deleted_at, now()) where user_id = $1 returning image', [author])
    await db.query('update reports set settled_at = now() where settled_at is null and post_id in (select id from posts where user_id = $1)', [author])
    await discard(db, all.rows.map((r) => r.image))
  }).then(() => true, (e) => {
    // Their account went away meanwhile, and the post with it. That's not this reviewer's sign-in failing.
    if (e instanceof HTTPException) return false
    throw e
  })
  if (!done) return c.json({ error: 'not found' }, 404)
  await emptyTrash()
  return c.body(null, 204)
})
