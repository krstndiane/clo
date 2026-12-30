// Two throwaway accounts against the deployed server. Needs NEON_AUTH_URL and NEON_API_URL.
import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { test } from 'node:test'

const { NEON_AUTH_URL: auth, NEON_API_URL: api } = process.env

async function signUp(name: string) {
  const post = await fetch(`${auth}/sign-up/email`, {
    method: 'POST',
    headers: { 'content-type': 'application/json', origin: new URL(auth!).origin },
    body: JSON.stringify({ email: `${name}-${randomUUID()}@example.com`, password: randomUUID(), name }),
  })
  assert.equal(post.status, 200, await post.clone().text())
  const cookie = post.headers.getSetCookie().map((c) => c.split(';')[0]).join('; ')
  const { token } = (await (await fetch(`${auth}/token`, { headers: { cookie } })).json()) as { token: string }
  const call = (method: string, path: string) => fetch(api + path, { method, headers: { authorization: `Bearer ${token}` } })
  const link = async (method: string, id: string) => ((await (await call(method, `/photos/${id}`)).json()) as { url: string }).url
  return { call, link, id: ((await (await call('GET', '/me')).json()) as { id: string }).id }
}

test('two real accounts stay apart, and a deleted one is gone', { skip: !auth || !api }, async () => {
  const [a, b] = await Promise.all([signUp('a'), signUp('b')])
  try {
    const id = randomUUID()
    const headers = { 'content-type': 'image/png' }
    const put = await fetch(await b.link('PUT', id), { method: 'PUT', headers, body: 'b photo' })
    assert.equal(put.status, 200)
    const bRead = await b.link('GET', id)
    assert.equal(await (await fetch(bRead)).text(), 'b photo')

    // Same photo id, asked by A: A's own empty slot, not B's photo.
    assert.equal((await fetch(await a.link('GET', id))).status, 404)
    // A's links edited to point at B's folder, and B's link without its signature.
    const swap = (url: string) => url.replace(a.id, b.id)
    assert.equal((await fetch(swap(await a.link('GET', id)))).status, 403)
    assert.equal((await fetch(swap(await a.link('PUT', id)), { method: 'PUT', headers, body: 'x' })).status, 403)
    assert.ok((await fetch(bRead.split('?')[0])).status >= 400)
    // A reading link can't write or delete.
    assert.equal((await fetch(bRead, { method: 'DELETE' })).status, 403)

    assert.equal((await a.call('DELETE', '/me')).status, 204)
    assert.equal((await a.call('GET', '/me')).status, 401)
    assert.equal(await (await fetch(bRead)).text(), 'b photo')

    assert.equal((await b.call('DELETE', '/me')).status, 204)
    assert.equal((await fetch(bRead)).status, 404)
  } finally {
    await Promise.all([a.call('DELETE', '/me'), b.call('DELETE', '/me')])
  }
})
