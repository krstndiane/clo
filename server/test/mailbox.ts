// Deployed to the `test` branch only. Catches Neon Auth's emails so tests can read the codes.
// GET /?email= gives the newest code, for made-up example.com addresses only.
import { Pool } from 'pg'

const pool = new Pool({ connectionString: process.env.DATABASE_URL, max: 2 })
pool.on('error', () => {})
// Two instances creating it at once trip over each other. Either way it exists.
const ready = pool.query('create table if not exists test_mailbox (at timestamptz default now(), email text, type text, event jsonb)').catch(() => {})

export default {
  async fetch(request: Request) {
    await ready
    if (request.method === 'GET') {
      const email = new URL(request.url).searchParams.get('email') ?? ''
      if (!email.endsWith('@example.com')) return new Response(null, { status: 404 })
      // Each code is given out once, so a second sign-in can't pick up the first one's.
      const { rows } = await pool.query(
        `with taken as (delete from test_mailbox where email = $1 and type = 'send.otp' returning at, event->'event_data'->>'otp_code' as code)
         select code from taken order by at desc limit 1`, [email])
      return rows[0] ? new Response(rows[0].code) : new Response(null, { status: 404 })
    }
    const event = (await request.json()) as { event_type: string; user?: { email?: string } }
    if (!event.user?.email?.endsWith('@example.com')) return Response.json({ allowed: true })
    await pool.query("delete from test_mailbox where at < now() - interval '1 day'")
    await pool.query('insert into test_mailbox (email, type, event) values ($1, $2, $3)', [event.user?.email, event.event_type, event])
    return Response.json({ allowed: true })
  },
}
