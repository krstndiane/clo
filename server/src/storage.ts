import { DeleteObjectsCommand, GetObjectCommand, ListObjectsV2Command, PutObjectCommand, S3Client } from '@aws-sdk/client-s3'
import { getSignedUrl } from '@aws-sdk/s3-request-presigner'

const s3 = new S3Client({ forcePathStyle: true, requestHandler: { requestTimeout: 15_000, connectionTimeout: 5_000 } })
const Bucket = 'closet'

export const put = (Key: string, Body: Uint8Array, ContentType: string) =>
  s3.send(new PutObjectCommand({ Bucket, Key, Body, ContentType }))

export const link = (Key: string, expiresIn = 300) => getSignedUrl(s3, new GetObjectCommand({ Bucket, Key }), { expiresIn })

export async function remove(keys: string[]) {
  for (let i = 0; i < keys.length; i += 1000) {
    const Objects = keys.slice(i, i + 1000).map((Key) => ({ Key }))
    const { Errors } = await s3.send(new DeleteObjectsCommand({ Bucket, Delete: { Objects, Quiet: true } }))
    if (Errors?.length) throw new Error(`Couldn't delete ${Errors.length} files`)
  }
}

export async function removeAll(Prefix: string) {
  for (;;) {
    const { Contents } = await s3.send(new ListObjectsV2Command({ Bucket, Prefix }))
    if (!Contents?.length) return
    await remove(Contents.map((o) => o.Key!))
  }
}
