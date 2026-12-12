import { createCipheriv, createDecipheriv, randomBytes, scrypt } from 'node:crypto'
import { zeroHash } from 'viem'
import { z } from 'zod'
import type { Backup, BackupRequest, Scope, Target, Verification } from '../../../packages/schema/index.ts'
import { applyRules, publicVersion, reconstructRoot, type Anchored } from './memory.ts'
import { canonical, hashOf } from './hashing.ts'
import { Problem } from './errors.ts'
import { referencesMatch } from './extract.ts'
import { scope } from './input.ts'
import type { Agent } from './agent.ts'

const format = 'memoanchor-backup-v1'
const kdf = { name: 'scrypt', n: 32768, r: 8, p: 1 } as const
const cipher = 'aes-256-gcm'
const envelope = z.strictObject({
  format: z.literal(format),
  kdf: z.strictObject({ name: z.literal(kdf.name), n: z.literal(kdf.n), r: z.literal(kdf.r), p: z.literal(kdf.p), salt: z.base64().length(24) }),
  cipher: z.strictObject({ name: z.literal(cipher), tag: z.base64().length(24), iv: z.base64().length(16) }),
  ciphertext: z.base64().min(1)
})
export const verifyBackupInput = scope.extend({
  backup: envelope, password: z.string().min(1).max(1024), importCurrent: z.boolean().optional()
})
export type Bundle = Target & Scope & { versions: Anchored[] }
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

export async function exportBackup(agent: Agent, req: BackupRequest) {
  const versions = agent.store.versions(req).filter(v => v.version <= req.version)
  if (versions.length !== req.version) throw new Problem(404, 'MISSING_VERSION', 'The requested history is incomplete.')
  return seal({ ...agent.chain.target, owner: req.owner, agentId: req.agentId, versions }, req.password)
}

// Recompute from plaintext and replay each edit. Never trust a supplied root in isolation.
function consistent(bundle: Bundle, scope: Scope, target: Target) {
  if (bundle.owner !== scope.owner || bundle.agentId !== scope.agentId ||
      bundle.chainId !== target.chainId || bundle.registry !== target.registry) return false
  const history: Anchored[] = []
  for (const record of bundle.versions) {
    if (record.owner !== scope.owner || record.agentId !== scope.agentId ||
        record.version !== history.length + 1 || record.parentRoot !== (history.at(-1)?.root ?? zeroHash) ||
        !/^0x[0-9a-f]{64}$/.test(record.txHash)) return false
    if (record.evidence) {
      const { extractionId, ...evidence } = record.evidence
      if (hashOf('extraction', evidence) !== extractionId || !referencesMatch(evidence, evidence.meeting)) return false
    }
    if (record.root !== reconstructRoot(record)) return false
    if (canonical(applyRules(record.change, history, record.evidence)) !== canonical(record.rules)) return false
    history.push(record)
  }
  return true
}

export async function verifyBackup(agent: Agent, req: z.infer<typeof verifyBackupInput>, readOnly: boolean): Promise<Verification> {
  const { chain, store } = agent
  const data = await openBackup(req.backup, req.password)
  const version = Array.isArray(data?.versions) ? data.versions.length : 0
  const mismatch = { status: 'mismatch' as const, version, head: null, rootMatches: false, canApprove: false, imported: false }
  try {
    if (!version || !consistent(data, req, chain.target)) return mismatch
  } catch { return mismatch }

  let head: number
  try {
    await chain.check()
    for (const item of data.versions) {
      if (await chain.root(req, item.version) !== item.root) return mismatch
      if (!(await chain.confirm(item, item.txHash))) return mismatch
    }
    head = await chain.head(req)
    if (head < version) return mismatch
  } catch (error) {
    if (error instanceof Problem && error.status === 409) return mismatch
    return { ...mismatch, status: 'unavailable', rootMatches: null }
  }
  const current = version === head
  const imported = current && req.importCurrent === true
  if (imported) store.transaction(() => {
    for (const item of data.versions) store.saveVersion(req, item)
  })
  return {
    status: current ? 'current' : 'historical', version, head, rootMatches: true,
    canApprove: current && !readOnly, imported, versions: data.versions.map(publicVersion)
  }
}
