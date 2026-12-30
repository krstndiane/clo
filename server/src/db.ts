import { attachDatabasePool } from '@neon/functions'
import { HTTPException } from 'hono/http-exception'
import { Pool, type PoolClient } from 'pg'

export const pool = new Pool({ connectionString: process.env.DATABASE_URL, max: 5 })
attachDatabasePool(pool)

/** Runs `work` in one transaction. Work for the same person takes turns, and stops once their account is gone. */
export async function inTurn<T>(userId: string, work: (db: PoolClient) => Promise<T>): Promise<T> {
  const db = await pool.connect()
  try {
    await db.query('begin')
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
