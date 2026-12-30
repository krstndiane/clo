import assert from 'node:assert/strict'
import { createHash, randomBytes, randomUUID } from 'node:crypto'
import { after, before, test } from 'node:test'
import { authPost, callAs, newAddress, type Person, signIn, tokenFor } from './people.ts'

/** The first 33 bytes of a PNG. */
function pngStart(width = 40, height = 40) {
  const b = Buffer.from('89504e470d0a1a0a0000000d49484452000000000000000008060000000000000000', 'hex').subarray(0, 33)
  b.writeUInt32BE(width, 16)
  b.writeUInt32BE(height, 20)
  return b
}
function photo(item: string = randomUUID(), size = 2000, width = 40) {
  const bytes = new Uint8Array(Buffer.concat([pngStart(width), randomBytes(size)]))
  return { item, bytes, name: `${item}-${createHash('sha256').update(bytes).digest('hex').slice(0, 16)}.png` }
}
const closet = (items: object[] = []) => ({ items, looks: [], plans: [], clashes: [], wears: [] })
const save = (data: object, baseRevision = 0, format = 1, writeId: string = randomUUID()) => ({ baseRevision, format, writeId, data })
const read = async (res: Response) => ({ status: res.status, body: (await res.json()) as any })

const people: Person[] = []
const person = async (name?: string) => {
  const p = await signIn(newAddress(name))
  people.push(p)
  return p
}
let a: Person, b: Person
before(async () => {
  ;[a, b] = await Promise.all([person('a'), person('b')])
})
after(() => Promise.all(people.map((p) => p.call('DELETE', '/me'))))

test('every route needs a signed-in person', async () => {
  const routes = [['GET', '/me'], ['DELETE', '/me'], ['GET', '/closet'], ['PUT', '/closet'], ['PUT', `/photos/${photo().name}`], ['POST', '/photos/links'], ['GET', '/nope']]
  for (const [method, path] of routes) {
    for (const token of [null, 'wrong', `${a.token!.slice(0, -4)}AAAA`]) {
      const body = method === 'GET' ? undefined : {}
      assert.equal((await callAs(token)(method, path, body)).status, 401, `${method} ${path}`)
    }
  }
})

test('Google’s page leads back to the app, carrying only the code', async () => {
  const back = async (query: string) => (await fetch(`${process.env.NEON_API_URL}/signed-in?${query}`, { redirect: 'manual' })).headers.get('location')
  assert.equal(await back('neon_auth_session_verifier=a%26b%3Dc&next=https://evil.example'), 'app.clo.signin://done?code=a%26b%3Dc')
  assert.equal(await back('error=access_denied'), 'app.clo.signin://done?error=failed')
})

test('A can’t read, change or delete B’s closet or photos', async () => {
  const p = photo()
  assert.equal((await b.call('PUT', `/photos/${p.name}`, p.bytes)).status, 204)
  assert.deepEqual(await read(await b.call('PUT', '/closet', save(closet([{ id: p.item, photo: p.name }])))), { status: 200, body: { revision: 1 } })

  assert.equal((await a.call('GET', '/closet')).status, 404)
  assert.deepEqual((await read(await a.call('POST', '/photos/links', { names: [p.name] }))).body, { links: {} })
  // A can't point at B's photo either, by name or by path.
  assert.deepEqual(await read(await a.call('PUT', '/closet', save(closet([{ id: p.item, photo: p.name }])))),
    { status: 422, body: { error: 'photos missing', missing: [p.name] } })
  for (const name of [`..%2F${b.id}%2F${p.name}`, `${b.id}%2F${p.name}`]) {
    assert.equal((await a.call('PUT', `/photos/${name}`, p.bytes)).status, 400)
  }

  const { links } = (await read(await b.call('POST', '/photos/links', { names: [p.name] }))).body
  // B's link: no writing, no deleting, nothing without its signature.
  assert.equal((await fetch(links[p.name], { method: 'DELETE' })).status, 403)
  assert.equal((await fetch(links[p.name], { method: 'PUT', body: 'x' })).status, 403)
  assert.ok((await fetch(links[p.name].split('?')[0])).status >= 400)

  // Somebody with a closet and photos of their own deletes everything; B's is untouched.
  assert.equal((await a.call('PUT', '/closet', save(closet()))).status, 200)
  const gone = await person('gone'), theirs = photo(p.item)
  assert.equal((await gone.call('PUT', `/photos/${theirs.name}`, theirs.bytes)).status, 204)
  assert.equal((await gone.call('PUT', '/closet', save(closet([{ id: theirs.item, photo: theirs.name }])))).status, 200)
  assert.equal((await gone.call('DELETE', '/me')).status, 204)
  assert.equal((await gone.call('GET', '/me')).status, 401)
  const mine = (await read(await b.call('GET', '/closet'))).body
  assert.equal(mine.revision, 1)
  assert.equal(mine.data.items[0].photo, p.name)
  assert.deepEqual(Buffer.from(await (await fetch(links[p.name])).arrayBuffer()), Buffer.from(p.bytes))
})

test('two phones can’t overwrite each other, and a lost reply isn’t another phone', async () => {
  const c = await person('c')
  const first = await Promise.all([1, 2, 3].map(() => c.call('PUT', '/closet', save(closet()))))
  assert.deepEqual(first.map((r) => r.status).sort(), [200, 409, 409])

  const mine = save(closet([{ id: randomUUID(), sample: 'sample-tote' }]), 1)
  assert.deepEqual(await read(await c.call('PUT', '/closet', mine)), { status: 200, body: { revision: 2 } })
  assert.deepEqual(await read(await c.call('PUT', '/closet', mine)), { status: 200, body: { revision: 2 } })
  assert.deepEqual(await read(await c.call('PUT', '/closet', save(closet(), 1))),
    { status: 409, body: { error: 'changed', revision: 2, writeId: mine.writeId } })

  // An app that knows a newer format saved last. The older one must not strip it.
  assert.equal((await c.call('PUT', '/closet', save(closet(), 2, 2))).status, 200)
  assert.equal((await read(await c.call('PUT', '/closet', save(closet(), 3, 1)))).body.error, 'newer format')
})

test('refuses closets and photos that aren’t right', { timeout: 40_000 }, async () => {
  const id = randomUUID()
  for (const data of [{}, { ...closet(), extra: [] }, { ...closet(), items: {} }, closet([{ id: 'x', sample: 'y' }]), closet([{ id }]),
    closet([{ id, photo: '../x.png' }]), closet([{ id, photo: photo().name }]), closet(Array(2001).fill({ id, sample: 'y' }))]) {
    assert.equal((await a.call('PUT', '/closet', save(data, 1))).status, 400)
  }
  for (const body of [null, [], 'x', { ...save(closet()), baseRevision: -1 }, { ...save(closet()), writeId: 1 }, save(closet(), 0, 2 ** 40), save(closet([{ id, sample: '\u0000' }]))]) {
    assert.equal((await a.call('PUT', '/closet', body)).status, 400)
  }
  assert.equal((await a.call('PUT', '/closet', save(closet([{ id, sample: 'y'.repeat(2.1e6) }]), 1))).status, 413)

  const p = photo(), other = photo()
  assert.equal((await a.call('PUT', `/photos/${p.name}`, other.bytes)).status, 400)
  const html = new Uint8Array(Buffer.from('<script>'))
  const named = `${id}-${createHash('sha256').update(html).digest('hex').slice(0, 16)}.png`
  assert.equal((await a.call('PUT', `/photos/${named}`, html)).status, 400)
  const wide = photo(undefined, 2000, 50_000)
  assert.equal((await a.call('PUT', `/photos/${wide.name}`, wide.bytes)).status, 400)
  const big = photo(undefined, 1024 * 1024)
  assert.equal((await a.call('PUT', `/photos/${big.name}`, big.bytes)).status, 413)
})

test('one busy person doesn’t hold up another', { timeout: 40_000 }, async () => {
  const pile = Array.from({ length: 40 }, () => photo(undefined, 300_000)).map((p) => a.call('PUT', `/photos/${p.name}`, p.bytes))
  const start = Date.now()
  assert.equal((await b.call('PUT', '/closet', save(closet(), 1))).status, 200)
  const waited = Date.now() - start
  assert.ok((await Promise.all(pile)).every((r) => r.status === 204))
  assert.ok(waited < 8000, `B waited ${waited} ms`)
})

test('a big upload with a bad token gets an answer', { timeout: 20_000 }, async () => {
  const p = photo(undefined, 900_000)
  const tries = Array.from({ length: 5 }, () => callAs('wrong')('PUT', `/photos/${p.name}`, p.bytes))
  assert.deepEqual((await Promise.all(tries)).map((r) => r.status), Array(5).fill(401))
})

test('deleting an account takes its photos, even one still uploading', async () => {
  const d = await person('d')
  const kept = photo(), late = photo(undefined, 900_000)
  await d.call('PUT', `/photos/${kept.name}`, kept.bytes)
  const link = (await read(await d.call('POST', '/photos/links', { names: [kept.name] }))).body.links[kept.name]
  const [upload, deleted] = await Promise.all([d.call('PUT', `/photos/${late.name}`, late.bytes), d.call('DELETE', '/me')])
  assert.equal(deleted.status, 204)
  assert.ok([204, 401].includes(upload.status))
  assert.equal((await fetch(link)).status, 404)
  const again = await signIn(d.email)
  people.push(again)
  assert.notEqual(again.id, d.id)
  assert.equal((await again.call('GET', '/closet')).status, 404)
})

test('starting an account with someone else’s address gets you nothing', async () => {
  const email = newAddress('owner')
  const password = randomUUID()
  const intruder = await authPost('/sign-up/email', { email, password, name: 'x' })
  const early = await tokenFor(intruder.cookie)
  assert.ok(early, 'Neon gives an unconfirmed account a token, so our server has to be the one to refuse it')
  assert.equal((await callAs(early)('GET', '/me')).status, 401)

  const owner = await signIn(email)
  people.push(owner)
  assert.equal((await owner.call('GET', '/me')).status, 200)
  // The intruder's old token, session and password are all useless now.
  assert.equal((await callAs(early)('GET', '/me')).status, 401)
  assert.equal(await tokenFor(intruder.cookie), null)
  assert.notEqual((await authPost('/sign-in/email', { email, password })).status, 200)
})
