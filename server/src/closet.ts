import { createHash } from 'node:crypto'
import { Hono } from 'hono'
import { bodyLimit } from 'hono/body-limit'
import type { Env } from './auth.ts'
import { inTurn, pool } from './db.ts'
import * as storage from './storage.ts'

const MB = 1024 * 1024
const uuid = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/
/** Item id, then the start of the picture's SHA-256: a changed photo is a new file. */
const photoName = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}-[0-9a-f]{16}\.png$/
const png = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])
const photoQuota = { bytes: 300 * MB, count: 2500 }
const maxInt = 2 ** 31 - 1

const lists = ['items', 'looks', 'plans', 'clashes', 'wears'] as const
type Save = { baseRevision: number; format: number; writeId: string; data: Record<string, unknown> }

/** The names of the photos in a well-formed save, or null. The rest of the closet is the phone's business. */
function photosIn(save: Save): string[] | null {
  const { baseRevision, format, writeId, data } = save ?? {}
  if (!Number.isInteger(baseRevision) || baseRevision < 0 || baseRevision >= maxInt || !Number.isInteger(format) || format < 1 || format > 1000) return null
  if (typeof writeId !== 'string' || !uuid.test(writeId) || typeof data !== 'object' || !data) return null
  if (Object.keys(data).length !== lists.length || !lists.every((k) => Array.isArray(data[k]))) return null
  const items = data.items as { id?: unknown; photo?: unknown; sample?: unknown }[]
  if (items.length > 2000) return null
  const names = new Set<string>()
  for (const item of items) {
    if (typeof item?.id !== 'string' || !uuid.test(item.id)) return null
    if (typeof item.photo === 'string' && photoName.test(item.photo) && item.photo.startsWith(item.id)) names.add(item.photo)
    else if (item.photo !== undefined || typeof item.sample !== 'string') return null
  }
  return [...names]
}

function parse(text: string): unknown {
  try { return JSON.parse(text) } catch { return null }
}

export const closet = new Hono<Env>()

closet.get('/closet', async (c) => {
  const { rows } = await pool.query(
    'select revision, format, write_id as "writeId", data from closets where user_id = $1', [c.var.userId])
  return rows[0] ? c.json(rows[0]) : c.json({ error: 'no closet yet' }, 404)
})

closet.put('/closet', bodyLimit({ maxSize: 2 * MB, onError: (c) => c.json({ error: 'too big' }, 413) }), async (c) => {
  const userId = c.var.userId
  const text = await c.req.text()
  // Postgres can't store this one character.
  const save = (text.includes('\\u0000') ? null : parse(text)) as Save
  const photos = photosIn(save)
  if (!photos) return c.json({ error: 'bad closet' }, 400)

  const answer = await inTurn(userId, async (db) => {
    const { rows } = await db.query('select revision, format, write_id from closets where user_id = $1', [userId])
    const now = rows[0] ?? { revision: 0, format: 0, write_id: null }
    // The reply to this very save was lost.
    if (now.write_id === save.writeId) return { status: 200, body: { revision: now.revision } } as const
    if (save.format < now.format) return { status: 409, body: { error: 'newer format', revision: now.revision, writeId: now.write_id } } as const
    if (save.baseRevision !== now.revision) return { status: 409, body: { error: 'changed', revision: now.revision, writeId: now.write_id } } as const

    const known = await db.query('update photos set used_at = now() where user_id = $1 and name = any($2) returning name', [userId, photos])
    if (known.rowCount !== photos.length) {
      const have = new Set(known.rows.map((r) => r.name))
      return { status: 422, body: { error: 'photos missing', missing: photos.filter((n) => !have.has(n)) } } as const
    }
    await db.query(
      `insert into closets (user_id, revision, format, write_id, data) values ($1, $2, $3, $4, $5)
       on conflict (user_id) do update set revision = excluded.revision, format = excluded.format,
         write_id = excluded.write_id, data = excluded.data, updated_at = now()`,
      [userId, now.revision + 1, save.format, save.writeId, JSON.stringify(save.data)])
    return { status: 200, body: { revision: now.revision + 1 } } as const
  })
  // The closet is safe by now. A failed tidy-up runs again after the next save.
  if (answer.status === 200) await tidy(userId).catch((e) => console.error('tidy failed', e.name))
  return c.json(answer.body, answer.status)
})

/** A week, because a phone may upload long before it gets to save. */
async function tidy(userId: string) {
  const old = await inTurn(userId, async (db) => {
    const { rows } = await db.query(
      `delete from photos where user_id = $1 and used_at < now() - interval '7 days' and name not in (
         select item->>'photo' from closets, jsonb_array_elements(data->'items') item
         where user_id = $1 and item->>'photo' is not null
       ) returning name`, [userId])
    return rows.map((r) => r.name as string)
  })
  if (!old.length) return
  // The record goes first, so a closet can never name a file that's gone. Skip any uploaded again since.
  await inTurn(userId, async (db) => {
    const back = new Set((await db.query('select name from photos where user_id = $1 and name = any($2)', [userId, old])).rows.map((r) => r.name))
    await storage.remove(old.filter((n) => !back.has(n)).map((n) => `${userId}/${n}`))
  })
}

/** Enough to know a phone can open it: the signature, then a sane width and height. */
function isPhoto(bytes: Buffer) {
  if (bytes.length < 33 || !bytes.subarray(0, 8).equals(png) || bytes.toString('latin1', 12, 16) !== 'IHDR') return false
  const width = bytes.readUInt32BE(16), height = bytes.readUInt32BE(20)
  return width > 0 && height > 0 && width <= 2000 && height <= 2000
}

closet.put('/photos/:name', bodyLimit({ maxSize: MB, onError: (c) => c.json({ error: 'too big' }, 413) }), async (c) => {
  const userId = c.var.userId
  const name = c.req.param('name')
  if (!photoName.test(name)) return c.json({ error: 'bad name' }, 400)
  const bytes = Buffer.from(await c.req.arrayBuffer())
  const hash = createHash('sha256').update(bytes).digest('hex').slice(0, 16)
  if (!isPhoto(bytes) || !name.endsWith(`-${hash}.png`)) return c.json({ error: 'bad photo' }, 400)

  return inTurn(userId, async (db) => {
    const { rows } = await db.query(
      'select coalesce(sum(bytes), 0)::int as used, count(*)::int as count from photos where user_id = $1 and name <> $2', [userId, name])
    if (rows[0].used + bytes.length > photoQuota.bytes || rows[0].count >= photoQuota.count) return c.json({ error: 'full' }, 413)
    await db.query(
      `insert into photos (user_id, name, bytes) values ($1, $2, $3)
       on conflict (user_id, name) do update set used_at = now()`, [userId, name, bytes.length])
    await storage.put(`${userId}/${name}`, bytes, 'image/png')
    return c.body(null, 204)
  })
})

/** Reading links for the caller's own photos. Names that aren't theirs are left out. */
closet.post('/photos/links', bodyLimit({ maxSize: 64 * 1024, onError: (c) => c.json({ error: 'too big' }, 413) }), async (c) => {
  const { names } = ((await c.req.json().catch(() => null)) ?? {}) as { names?: unknown }
  if (!Array.isArray(names) || names.length > 100 || !names.every((n) => typeof n === 'string')) return c.json({ error: 'bad names' }, 400)
  const { rows } = await pool.query('select name from photos where user_id = $1 and name = any($2)', [c.var.userId, names])
  const links = await Promise.all(rows.map(async ({ name }) => [name, await storage.link(`${c.var.userId}/${name}`)]))
  return c.json({ links: Object.fromEntries(links) })
})
