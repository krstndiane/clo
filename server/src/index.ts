import { DeleteObjectsCommand, GetObjectCommand, ListObjectsV2Command, PutObjectCommand, S3Client } from '@aws-sdk/client-s3'
import { getSignedUrl } from '@aws-sdk/s3-request-presigner'
import { attachDatabasePool } from '@neon/functions'
import { createRemoteJWKSet, errors, jwtVerify } from 'jose'
import { Pool } from 'pg'
import { createApp } from './app.ts'

const pool = new Pool({ connectionString: process.env.DATABASE_URL, max: 5 })
attachDatabasePool(pool)
const s3 = new S3Client({ forcePathStyle: true })
const jwks = createRemoteJWKSet(new URL(process.env.NEON_AUTH_JWKS_URL!))
const issuer = new URL(process.env.NEON_AUTH_BASE_URL!).origin
const Bucket = 'closet'
const expiresIn = 300

export default createApp({
  async user(token) {
    let id: string | undefined
    try {
      id = (await jwtVerify(token, jwks, { issuer, audience: issuer })).payload.sub
    } catch (e) {
      if (e instanceof errors.JWKSTimeout) throw e
      return null
    }
    // A token outlives its account by up to 15 minutes, so check the account too.
    const { rows } = await pool.query('select id::text, email from neon_auth."user" where id::text = $1', [id])
    return rows[0] ?? null
  },
  photos: {
    putURL: (Key) => getSignedUrl(s3, new PutObjectCommand({ Bucket, Key, ContentType: 'image/png' }), { expiresIn }),
    getURL: (Key) => getSignedUrl(s3, new GetObjectCommand({ Bucket, Key }), { expiresIn }),
    async deleteAll(Prefix) {
      for (;;) {
        const { Contents } = await s3.send(new ListObjectsV2Command({ Bucket, Prefix }))
        if (!Contents?.length) return
        const { Errors } = await s3.send(
          new DeleteObjectsCommand({ Bucket, Delete: { Objects: Contents.map(({ Key }) => ({ Key })), Quiet: true } }),
        )
        if (Errors?.length) throw new Error(`Couldn't delete ${Errors.length} photos`)
      }
    },
  },
  async deleteUser(id) {
    await pool.query('delete from neon_auth."user" where id::text = $1', [id])
  },
})
