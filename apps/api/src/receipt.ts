import { z } from 'zod'
import type { Receipt, Scope, Verification } from '../../../packages/schema/index.ts'
import { scope, hash } from './input.ts'
import { Problem } from './errors.ts'
import type { Registry } from './chain.ts'
import { approvalDigest } from './memory.ts'

// Hash the exact supplied strings. Never trim, normalize or reformat a receipt on read.
const publication = z.strictObject({
  owner: z.templateLiteral(['0x', z.string()]), agentId: z.string(),
  version: z.number().int().positive(), root: hash, operationId: hash, extractionId: hash,
  audience: z.string(),
  draft: z.strictObject({ body: z.string(), citations: z.array(z.strictObject({lineId: z.string(), quote: z.string()})) })
})
export const verifyReceiptInput = scope.extend({ receipt: z.strictObject({
  format: z.literal('memoanchor-receipt-v1'), chainId: z.number().int(), registry: z.templateLiteral(['0x', z.string()]),
  txHash: hash, digest: hash, salt: hash, approved: publication, delivered: publication
}) })

export async function verifyReceipt(chain: Registry, req: Scope & { receipt: Receipt }): Promise<Verification> {
  const r = req.receipt
  const { txHash, approved, delivered, salt, digest } = r
  const mismatch = { txHash, status: 'mismatch' as const, approvedMatches: false, deliveryMatches: false }
  if (r.chainId !== chain.target.chainId || r.registry !== chain.target.registry ||
      approved.owner !== req.owner || approved.agentId !== req.agentId) return mismatch
  try {
    const result = await chain.confirm({ ...approved, digest }, txHash)
    if (!result) return mismatch
    const approvedMatches = approvalDigest(approved, salt) === digest
    const deliveryMatches = approvalDigest(delivered, salt) === digest
    return { status: approvedMatches && deliveryMatches ? 'verified' : 'mismatch', txHash, approvedMatches, deliveryMatches }
  } catch (error) {
    if (error instanceof Problem && error.status === 409) return mismatch
    return { status: 'unavailable', txHash, approvedMatches: null, deliveryMatches: null }
  }
}
