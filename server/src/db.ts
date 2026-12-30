import { attachDatabasePool } from '@neon/functions'
import { HTTPException } from 'hono/http-exception'
import { Pool, type PoolClient } from 'pg'

export const pool = new Pool({ connectionString: process.env.DATABASE_URL, max: 10, connectionTimeoutMillis: 10_000 })
attachDatabasePool(pool)

const waiting = new Map<string, Promise<unknown>>()

/** Runs `work` in one transaction. Work for the same person takes turns, and stops once their account is gone. */
export function inTurn<T>(userId: string, work: (db: PoolClient) => Promise<T>): Promise<T> {
  // Queue here first, so one busy person can't use up the connections. The database lock covers other instances.
  const turn = (waiting.get(userId) ?? Promise.resolve()).catch(() => {}).then(() => locked(userId, work))
  waiting.set(userId, turn)
  const done = () => { if (waiting.get(userId) === turn) waiting.delete(userId) }
  turn.then(done, done)
  return turn
}

async function locked<T>(userId: string, work: (db: PoolClient) => Promise<T>): Promise<T> {
  const db = await pool.connect()
  try {
    await db.query('begin')
    await db.query("set local lock_timeout = '15s'")
    await db.query('select pg_advisory_xact_lock(hashtextextended($1, 0))', [userId])
    const { rowCount } = await db.query('select from neon_auth."user" where id = $1', [userId])
    if (!rowCount) throw new HTTPException(401)
    const result = await work(db)
    await db.query('commit')
    return result
  } catch (e) {
    await db.query('rollback').catch(() => {})
    throw e
  } finally {
    db.release()
  }
}
