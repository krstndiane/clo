import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { after, before, test } from 'node:test'
import { Client } from 'pg'
import { addressHash } from '../src/hash.ts'
import { newAddress, type Person, signIn } from './people.ts'

const db = new Client({ connectionString: process.env.TEST_DATABASE_URL })
const people: Person[] = []
const read = async (res: Response) => ({ status: res.status, body: (await res.json()) as any })
const status = async (res: Promise<Response>) => (await res).status

/** The smallest thing that says it is a JPEG of this size. */
function jpeg(width = 720, height = 900, size = 500) {
  const b = Buffer.alloc(size)
  Buffer.from([0xff, 0xd8, 0xff, 0xc0, 0x00, 0x11, 0x08, height >> 8, height & 255, width >> 8, width & 255]).copy(b)
  b.writeUInt16BE(0xffd9, size - 2)
  return b.toString('base64')
}
const name = () => `t${randomUUID().replaceAll('-', '').slice(0, 14)}`

/** Someone who has agreed to the rules and picked a name. `trusted`: a reviewer let their first post through. */
async function member({ trusted = true, old = true } = {}) {
  const p = await signIn(newAddress('member'))
  people.push(p)
  if (old) await db.query(`update neon_auth."user" set "createdAt" = now() - interval '3 days' where id = $1`, [p.id])
  assert.equal(await status(p.call('PUT', '/community/terms')), 204)
  assert.equal(await status(p.call('PUT', '/me/username', { username: name() })), 204)
  if (trusted) {
    const first = await post(p)
    await db.query('update posts set approved_at = now() where id = $1', [first])
  }
  return p
}
async function post(p: Person, caption = 'Hello') {
  const { status, body } = await read(await p.call('POST', '/posts', { caption, image: jpeg() }))
  assert.equal(status, 201, JSON.stringify(body))
  return body.id as string
}
async function feed(p: Person, query = '') {
  const all: any[] = []
  for (let next: string | null = ''; next !== null;) {
    const { body } = await read(await p.call('GET', `/posts?${query}${next && `&before=${next}`}`))
    all.push(...body.posts)
    next = all.length > 200 ? null : body.next
  }
  return all
}
const sees = async (p: Person, id: string) => (await feed(p)).some((x) => x.id === id)

before(async () => {
  await db.connect()
  await db.query("update switches set is_on = true where name = 'community'")
})
after(async () => {
  await Promise.all(people.map((p) => p.call('DELETE', '/me')))
  await db.query('delete from bans')
  await db.end()
})

test('nothing works before the switch, the rules and a name', async () => {
  const p = await signIn(newAddress('new'))
  people.push(p)
  const routes = [['GET', '/posts'], ['POST', '/posts'], ['PUT', '/me/username'], ['GET', '/me/blocks'], ['GET', '/review'], ['PUT', `/posts/${randomUUID()}/like`], ['PUT', `/users/${randomUUID()}/block`]]
  const all = (error: string) => Promise.all(routes.map(async ([m, path]) =>
    assert.deepEqual(await read(await p.call(m, path, m === 'GET' ? undefined : {})), { status: 403, body: { error } }, path)))
  await db.query("update switches set is_on = false where name = 'community'")
  try { await all('closed') } finally { await db.query("update switches set is_on = true where name = 'community'") }
  await all('terms')
  await p.call('PUT', '/community/terms')
  assert.equal((await read(await p.call('POST', '/posts', { image: jpeg() }))).body.error, 'username')
  const me = (await read(await p.call('GET', '/community'))).body
  assert.deepEqual(me, { open: true, reviewer: false, username: null, agreed: true, banned: false, waiting: 0 })
})

test('usernames: one each, once a week, nothing rude', async () => {
  const [a, b] = await Promise.all([member({ trusted: false }), member({ trusted: false })])
  const mine = (await read(await a.call('GET', '/community'))).body.username
  assert.equal(await status(b.call('PUT', '/me/username', { username: name() })), 429)
  await db.query("update profiles set named_at = now() - interval '8 days' where user_id = $1", [b.id])
  assert.equal(await status(b.call('PUT', '/me/username', { username: mine })), 409)
  for (const [username, code] of [['ab', 400], ['Has Space', 400], ['xfuckx', 422], ['clo', 422]]) {
    assert.equal(await status(b.call('PUT', '/me/username', { username })), code)
  }
})

test('a first post waits for a reviewer; later ones don’t', async () => {
  const [author, reader, reviewer] = await Promise.all([member({ trusted: false }), member(), member()])
  const first = await post(author)
  assert.equal(await sees(reader, first), false)
  assert.equal((await feed(author, 'mine')).find((p) => p.id === first).state, 'waiting')
  // Only reviewers may look at the queue or decide.
  assert.equal(await status(reader.call('GET', '/review')), 404)
  assert.equal(await status(author.call('POST', `/review/${first}`, { action: 'keep' })), 404)

  await db.query('insert into reviewers values ($1)', [reviewer.id])
  assert.ok((await read(await reviewer.call('GET', '/review'))).body.posts.some((p: any) => p.id === first))
  assert.equal(await status(reviewer.call('POST', `/review/${first}`, { action: 'keep' })), 204)
  assert.equal(await sees(reader, first), true)
  assert.equal(await sees(reader, await post(author, 'Second')), true)
})

test('A can’t delete, change or act as B', async () => {
  const [a, b] = await Promise.all([member(), member()])
  const theirs = await post(b)
  assert.equal(await status(a.call('DELETE', `/posts/${theirs}`)), 404)
  assert.equal(await sees(a, theirs), true)
  // Likes are your own, and nobody is told about anybody else's.
  assert.equal(await status(a.call('PUT', `/posts/${theirs}/like`)), 204)
  assert.equal(await status(a.call('PUT', `/posts/${theirs}/like`)), 204)
  await b.call('DELETE', `/posts/${theirs}/like`)
  const [forA, forB] = (await Promise.all([feed(a), feed(b, 'mine')])).map((f) => f.find((p) => p.id === theirs))
  assert.equal(forA.liked, true)
  assert.equal(forB.liked, false)
  assert.deepEqual(Object.keys(forB).sort(), ['author', 'authorId', 'caption', 'created', 'id', 'image', 'liked', 'mine', 'state'])
  assert.equal((await fetch(forA.image)).status, 200)

  assert.equal(await status(b.call('DELETE', `/posts/${theirs}`)), 204)
  assert.equal(await sees(a, theirs), false)
  assert.equal((await fetch(forA.image)).status, 404)
  assert.equal(await status(a.call('PUT', `/posts/${theirs}/like`)), 404)
})

test('blocking works both ways, everywhere', async () => {
  const [a, b, c] = await Promise.all([member(), member(), member()])
  const [byA, byB] = [await post(a), await post(b)]
  assert.equal(await status(a.call('PUT', `/users/${a.id}/block`)), 400)
  assert.equal(await status(a.call('PUT', `/users/${b.id}/block`)), 204)
  assert.deepEqual([await sees(a, byB), await sees(b, byA), await sees(c, byB)], [false, false, true])
  for (const [who, id] of [[a, byB], [b, byA]] as const) {
    assert.equal(await status(who.call('PUT', `/posts/${id}/like`)), 404)
    assert.equal(await status(who.call('POST', `/posts/${id}/report`, { reason: 'x' })), 404)
  }
  assert.deepEqual((await read(await a.call('GET', '/me/blocks'))).body.people.map((p: any) => p.id), [b.id])
  assert.deepEqual((await read(await b.call('GET', '/me/blocks'))).body.people, [])
  await b.call('DELETE', `/users/${a.id}/block`)
  assert.equal(await sees(b, byA), false, 'B can’t undo A’s block')
  await a.call('DELETE', `/users/${b.id}/block`)
  assert.equal(await sees(b, byA), true)
})

test('three reports hide a post, until a reviewer keeps it', async () => {
  const [author, reviewer, fresh, ...reporters] = await Promise.all([member(), member(), member({ old: false }), member(), member(), member(), member()])
  await db.query('insert into reviewers values ($1)', [reviewer.id])
  const id = await post(author), report = (p: Person) => status(p.call('POST', `/posts/${id}/report`, { reason: 'Spam' }))
  assert.equal(await report(author), 404)
  // The same person three times, and an account made today, don't add up.
  assert.deepEqual([await report(reporters[0]), await report(reporters[0]), await report(reporters[0]), await report(fresh)], [204, 204, 204, 204])
  assert.equal(await sees(reviewer, id), true)
  await Promise.all([report(reporters[1]), report(reporters[2])])
  assert.equal(await sees(reporters[3], id), false)
  assert.equal((await feed(author, 'mine')).find((p) => p.id === id).state, 'hidden')

  const seen = (await read(await reviewer.call('GET', '/review'))).body.posts.find((p: any) => p.id === id)
  assert.deepEqual([seen.reasons.length, seen.hidden], [4, true])
  for (const r of [...reporters, fresh]) assert.ok(!JSON.stringify(seen).includes(r.id), 'a reporter is named')
  assert.equal(await status(reviewer.call('POST', `/review/${id}`, { action: 'keep' })), 204)
  assert.equal(await sees(reporters[3], id), true)
  await report(reporters[3])
  assert.equal(await sees(reviewer, id), true, 'old reports counted again')
})

test('a ban removes everything and survives a new account', async () => {
  const [author, reviewer, reader] = await Promise.all([member(), member(), member()])
  await db.query('insert into reviewers values ($1)', [reviewer.id])
  const [one, two] = [await post(author), await post(author)]
  const picture = (await feed(reader)).find((p) => p.id === two).image
  assert.equal(await status(reviewer.call('POST', `/review/${one}`, { action: 'ban' })), 204)
  assert.deepEqual([await sees(reader, one), await sees(reader, two)], [false, false])
  assert.equal((await fetch(picture)).status, 404)
  assert.equal((await read(await author.call('POST', '/posts', { image: jpeg() }))).body.error, 'banned')
  // Their own closet is still theirs.
  assert.equal(await status(author.call('GET', '/closet')), 404)

  assert.equal(await status(author.call('DELETE', '/me')), 204)
  const back = await signIn(author.email)
  people.push(back)
  assert.equal((await read(await back.call('GET', '/community'))).body.banned, true)
  assert.equal(await status(back.call('PUT', '/community/terms')), 403)
  assert.equal(addressHash('J.uan+clo@gmail.com'), addressHash('juan@googlemail.com'))
  assert.notEqual(addressHash('juan+a@school.edu.ph'), addressHash('juan@school.edu.ph'))
})

test('a late decision can’t undo another one', async () => {
  const [author, reviewer] = await Promise.all([member({ trusted: false }), member()])
  await db.query('insert into reviewers values ($1)', [reviewer.id])
  const id = await post(author)
  assert.equal(await status(reviewer.call('POST', `/review/${id}`, { action: 'remove' })), 204)
  assert.equal(await status(reviewer.call('POST', `/review/${id}`, { action: 'keep' })), 204)
  const next = await post(author)
  assert.equal((await feed(author, 'mine')).find((p) => p.id === next).state, 'waiting', 'a removed post earned a free pass')

  // Banned while this one was on its way.
  const all = await Promise.all([...Array.from({ length: 6 }, () => author.call('POST', '/posts', { image: jpeg() })), reviewer.call('POST', `/review/${next}`, { action: 'ban' })])
  assert.equal(all.at(-1)!.status, 204)
  assert.equal((await db.query('select from posts where user_id = $1 and deleted_at is null', [author.id])).rowCount, 0)
})

test('a hidden post stays in the queue when its reporters leave', async () => {
  const [author, reviewer, ...reporters] = await Promise.all([member(), member(), member(), member(), member()])
  await db.query('insert into reviewers values ($1)', [reviewer.id])
  const id = await post(author)
  await Promise.all(reporters.map((r) => r.call('POST', `/posts/${id}/report`, { reason: 'x' })))
  await Promise.all(reporters.map((r) => r.call('DELETE', '/me')))
  const seen = (await read(await reviewer.call('GET', '/review'))).body.posts.find((p: any) => p.id === id)
  assert.deepEqual([seen?.hidden, seen?.reasons], [true, []])
})

test('files are never forgotten', async () => {
  const p = await member(), id = await post(p)
  const { image } = (await read(await p.call('GET', `/posts/${id}`))).body
  assert.equal((await fetch(image)).status, 200)
  assert.equal(await status(p.call('DELETE', '/me')), 204)
  assert.equal((await fetch(image)).status, 404)
  const left = await db.query("select key from trash where due <= now() or key like $1", [`${p.id}%`])
  assert.deepEqual(left.rows, [])
})

test('limits, bad pictures and rude captions', async () => {
  const p = await member()
  for (const body of [{}, { image: 'aGk=' }, { image: jpeg(4000) }, { image: jpeg(720, 900, 160 * 1024) }, { image: jpeg(0, 900) }, { image: jpeg().slice(0, -8) }, { image: jpeg(), caption: 'x'.repeat(201) }]) {
    assert.equal(await status(p.call('POST', '/posts', body)), 400)
  }
  assert.equal(await status(p.call('POST', '/posts', { image: jpeg(), caption: 'fuck' })), 422)
  // Nine more fit in the day, sent all at once. Deleting one doesn't make room.
  const made = await Promise.all(Array.from({ length: 12 }, () => p.call('POST', '/posts', { image: jpeg() })))
  assert.deepEqual(made.map((r) => r.status).sort(), [...Array(9).fill(201), 429, 429, 429])
  const { id } = (await made.find((r) => r.status === 201)!.json()) as { id: string }
  await p.call('DELETE', `/posts/${id}`)
  assert.equal(await status(p.call('POST', '/posts', { image: jpeg() })), 429)
})

test('pages never skip or repeat a post', async () => {
  const [p, reader] = await Promise.all([member(), member()])
  // Same moment, so only the id tells them apart.
  await db.query(`insert into posts (user_id, image, approved_at, created_at) select $1, 'posts/test-' || gen_random_uuid(), now(), now() from generate_series(1, 45)`, [p.id])
  const ids = (await feed(reader)).map((x) => x.id)
  assert.equal(new Set(ids).size, ids.length)
  assert.equal((await feed(p, 'mine')).length, 46)
  assert.equal(await status(reader.call('GET', "/posts?before=1_x';--")), 400)
})
