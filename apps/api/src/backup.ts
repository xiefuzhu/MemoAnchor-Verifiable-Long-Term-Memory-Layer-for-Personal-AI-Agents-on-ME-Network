import { createCipheriv, createDecipheriv, randomBytes, scrypt } from 'node:crypto'
import { z } from 'zod'
import type { Backup, Scope, Target, ToolReceipt } from '../../../packages/schema/index.ts'
import type { Checkpoint } from './memory.ts'
import { Problem } from './errors.ts'

const format = 'memoanchor-personal-v1'
const kdf = { name: 'scrypt', n: 32768, r: 8, p: 1 } as const
const cipher = 'aes-256-gcm'
export const envelope = z.strictObject({
  format: z.literal(format),
  kdf: z.strictObject({ name: z.literal(kdf.name), n: z.literal(kdf.n), r: z.literal(kdf.r), p: z.literal(kdf.p), salt: z.base64().length(24) }),
  cipher: z.strictObject({ name: z.literal(cipher), tag: z.base64().length(24), iv: z.base64().length(16) }),
  ciphertext: z.base64().min(1)
})
export type Bundle = Scope & Target & { versions: Checkpoint[]; actions: ToolReceipt[] }
const from64 = (s: string) => Buffer.from(s, 'base64')
const fresh = (n: number) => randomBytes(n).toString('base64')
function derive(password: string, salt: string) {
  return new Promise<Buffer>((resolve, reject) => {
    scrypt(password, from64(salt), 32, { N: kdf.n, r: kdf.r, p: kdf.p, maxmem: 64 * 1024 * 1024 },
      (err, key) => err ? reject(err) : resolve(key))
  })
}

export async function seal(data: Bundle, password: string): Promise<Backup> {
  const params = { ...kdf, salt: fresh(16) }
  const iv = fresh(12)
  const key = await derive(password, params.salt)
  const box = createCipheriv(cipher, key, from64(iv))
  box.setAAD(Buffer.from(format))
  const encrypted = Buffer.concat([box.update(JSON.stringify(data)), box.final()])
  return {
    format, kdf: params, cipher: { name: cipher, tag: box.getAuthTag().toString('base64'), iv },
    ciphertext: encrypted.toString('base64')
  }
}

export async function openBackup(pack: Backup, password: string): Promise<Bundle> {
  const key = await derive(password, pack.kdf.salt)
  try {
    const box = createDecipheriv(cipher, key, from64(pack.cipher.iv))
    box.setAAD(Buffer.from(format))
    box.setAuthTag(from64(pack.cipher.tag))
    const plain = Buffer.concat([box.update(from64(pack.ciphertext)), box.final()])
    return JSON.parse(plain.toString('utf8'))
  } catch {
    throw new Problem(422, 'DECRYPT_FAILED', 'Check the backup password and file integrity.')
  }
}
