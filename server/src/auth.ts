import { createMiddleware } from 'hono/factory'
import { createRemoteJWKSet, errors, jwtVerify } from 'jose'
import { pool } from './db.ts'

export type Env = { Variables: { userId: string; email: string } }

const jwks = createRemoteJWKSet(new URL(process.env.NEON_AUTH_JWKS_URL!))
const issuer = new URL(process.env.NEON_AUTH_BASE_URL!).origin

/**
 * The account must have a confirmed address, now and when the token was made. Anyone can start an account
 * with someone else's address and a password; Neon shuts them out once the owner signs in, but not their last token.
 */
async function userFor(token: string) {
  let id: string | undefined
  try {
    const { payload } = await jwtVerify(token, jwks, { issuer, audience: issuer })
    if (payload.emailVerified !== true) return null
    id = payload.sub
    if (!id || !/^[0-9a-f-]{36}$/i.test(id)) return null
  } catch (e) {
    if (e instanceof errors.JOSEError && !(e instanceof errors.JWKSTimeout)) return null
    throw e
  }
  const { rows } = await pool.query('select id::text, email from neon_auth."user" where id = $1::uuid and "emailVerified"', [id])
  return rows[0] as { id: string; email: string } | undefined
}

export const signedIn = createMiddleware<Env>(async (c, next) => {
  const token = c.req.header('authorization')?.match(/^Bearer (.+)$/i)?.[1]
  const user = token ? await userFor(token) : null
  if (!user) return c.json({ error: 'unauthorized' }, 401)
  c.set('userId', user.id)
  c.set('email', user.email)
  await next()
})
