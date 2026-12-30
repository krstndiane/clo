// Applies server/migrations in order, once each. DATABASE_URL=... npm run migrate
import { readdirSync, readFileSync } from 'node:fs'
import { Client } from 'pg'

const dir = new URL('../migrations/', import.meta.url)
const db = new Client({ connectionString: process.env.DATABASE_URL })
await db.connect()
await db.query('begin')
await db.query('select pg_advisory_xact_lock(1)')
await db.query('create table if not exists migrations (name text primary key, at timestamptz not null default now())')
const done = new Set((await db.query('select name from migrations')).rows.map((r) => r.name))
for (const name of readdirSync(dir).filter((f) => f.endsWith('.sql')).sort()) {
  if (done.has(name)) continue
  await db.query(readFileSync(new URL(name, dir), 'utf8'))
  await db.query('insert into migrations (name) values ($1)', [name])
  console.log('applied', name)
}
await db.query('commit')
await db.end()
