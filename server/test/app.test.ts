import assert from 'node:assert/strict'
import { beforeEach, test } from 'node:test'
import { createApp } from '../src/app.ts'

const photo = '11111111-1111-4111-8111-111111111111'
let photos: Set<string>
let users: Map<string, { id: string; email: string }>
let app: ReturnType<typeof createApp>

beforeEach(() => {
  photos = new Set([`a/${photo}`, `b/${photo}`])
  users = new Map([
    ['token-a', { id: 'a', email: 'a@example.com' }],
    ['token-b', { id: 'b', email: 'b@example.com' }],
  ])
  app = createApp({
    user: async (token) => users.get(token) ?? null,
    photos: {
      putURL: async (key) => `put:${key}`,
      getURL: async (key) => `get:${key}`,
      deleteAll: async (prefix) => photos.forEach((k) => k.startsWith(prefix) && photos.delete(k)),
    },
    deleteUser: async (id) => users.forEach((u, t) => u.id === id && users.delete(t)),
  })
})

const call = (method: string, path: string, token?: string) =>
  app.request(path, { method, headers: token ? { authorization: `Bearer ${token}` } : {} })

test('every route needs a signed-in user', async () => {
  for (const [method, path] of [['GET', '/me'], ['DELETE', '/me'], ['GET', `/photos/${photo}`], ['PUT', `/photos/${photo}`], ['GET', '/nope']]) {
    assert.equal((await call(method, path)).status, 401)
    assert.equal((await call(method, path, 'wrong')).status, 401)
  }
})

test('photo links only ever point at the caller’s own photos', async () => {
  assert.deepEqual(await (await call('GET', `/photos/${photo}`, 'token-a')).json(), { url: `get:a/${photo}` })
  assert.deepEqual(await (await call('PUT', `/photos/${photo}`, 'token-b')).json(), { url: `put:b/${photo}` })
  for (const id of [`..%2Fb%2F${photo}`, `b%2F${photo}`, `%2E%2E%2Fb`, 'x']) {
    const res = await call('GET', `/photos/${id}`, 'token-a')
    assert.equal(res.status, 400, id)
  }
})

test('deleting an account takes only that person’s photos and sign-in', async () => {
  assert.equal((await call('DELETE', '/me', 'token-a')).status, 204)
  assert.deepEqual([...photos], [`b/${photo}`])
  assert.equal((await call('GET', '/me', 'token-a')).status, 401)
  assert.equal((await call('GET', '/me', 'token-b')).status, 200)
})
