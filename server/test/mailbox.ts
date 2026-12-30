// Deployed to the `test` branch only. Catches Neon Auth's emails so tests can read the codes.
import { Pool } from 'pg'

const pool = new Pool({ connectionString: process.env.DATABASE_URL, max: 2 })
pool.on('error', () => {})
const ready = pool.query('create table if not exists test_mailbox (at timestamptz default now(), email text, type text, event jsonb)')

export default {
  async fetch(request: Request) {
    const event = (await request.json()) as { event_type: string; user?: { email?: string } }
    await ready
    await pool.query('insert into test_mailbox (email, type, event) values ($1, $2, $3)', [event.user?.email, event.event_type, event])
    return Response.json({ allowed: true })
  },
}
