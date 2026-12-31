import type { PoolClient } from 'pg'
import { pool } from './db.ts'
import * as storage from './storage.ts'

type Db = Pick<PoolClient, 'query'>

export const discard = (db: Db, keys: string[]) =>
  db.query('insert into trash (key) select unnest($1::text[]) on conflict (key) do update set due = now()', [keys])

/** Before an upload: if nothing claims the file within the hour, it goes. */
export const expect = (key: string) => pool.query("insert into trash (key, due) values ($1, now() + interval '1 hour')", [key])
export const claim = (db: Db, key: string) => db.query('delete from trash where key = $1', [key])

/** Called after anything that discards. What fails stays on the list for the next call. */
export async function emptyTrash() {
  const db = await pool.connect()
  try {
    await db.query('begin')
    const { rows } = await db.query(
      'delete from trash where key in (select key from trash where due <= now() order by due limit 200 for update skip locked) returning key')
    const keys = rows.map((r) => r.key as string)
    await storage.remove(keys.filter((k) => !k.endsWith('/')))
    for (const prefix of keys.filter((k) => k.endsWith('/'))) await storage.removeAll(prefix)
    await db.query('commit')
  } catch (e) {
    await db.query('rollback').catch(() => {})
    console.error('trash kept for later', (e as Error).name)
  } finally {
    db.release()
  }
}
