import { z } from 'zod'
import { getAddress, isAddress, type Hex } from 'viem'
import { toEvm } from './identity.ts'

const text = z.string().trim().min(1).max(8000)
const id = z.string().trim().min(1).max(120)
export const hash = z.string().regex(/^0x[0-9a-fA-F]{64}$/).transform(v => v.toLowerCase() as Hex)
export const owner = z.string().refine(v => isAddress(v)).transform(v => getAddress(v))
export const identityQuery = z.object({
  owner: z.union([owner, z.string().startsWith('me1').transform((address, ctx) => {
    try { return toEvm(address) }
    catch {
      ctx.addIssue({ code: 'custom', message: 'Enter a valid ME address.' })
      return z.NEVER
    }
  })])
})
export const scope = z.object({ owner, agentId: id })
const version = z.number().int().positive().safe()
const ruleId = z.enum(['publicName', 'review', 'groupByOwner'])
const line = z.object({ id, speaker: id, text, private: z.boolean().optional() })
export const meeting = z.object({
  meetingId: id, title: text,
  lines: z.array(line).min(1).max(500).refine(lines => new Set(lines.map(l => l.id)).size === lines.length, 'Line IDs must be unique')
})
const decision = z.object({ text, lineId: id, sourceLineIds: z.array(id).max(500).optional() })
const audiences = z.array(id).nonempty()
const candidate = z.object({ lineId: id, audiences: audiences.optional() })
// Providers may return joint owners as a JSON array. Keep the existing wire
// shape while retaining each distinct name in the order supplied.
const actionOwner = z.union([id, z.array(id).nonempty().transform(names =>
  [...new Set(names)].join(' & ')).pipe(id)]).nullable()
export const findings = z.object({
  decisions: z.array(decision),
  actions: z.array(decision.extend({ owner: actionOwner, due: id.nullable() })),
  candidates: z.array(z.discriminatedUnion('id', [
    candidate.extend({ id: z.literal('publicName'), from: id, to: id }),
    candidate.extend({ id: z.enum(['review', 'groupByOwner']) })
  ])).default([]),
  restrictions: z.array(z.object({ lineId: id, text, terms: z.array(id).optional() })).optional()
})
export const extract = z.object({ meeting, engine: z.enum(['model', 'fixture']) })
export const change = z.discriminatedUnion('kind', [
  z.object({ kind: z.enum(['save', 'replay']), extractionId: hash, adopt: z.array(ruleId), remove: z.array(ruleId),
    audiences: z.partialRecord(ruleId, audiences).optional(), nameFrom: id.optional() }),
  z.object({ kind: z.literal('restore'), ruleId, sourceVersion: version, nameFrom: id.optional() })
])
export const versionRequest = scope.extend({ parent: z.number().int().nonnegative().safe(), change })
export const extractionRef = z.object({ extractionId: hash })
export const jobRef = z.object({ jobId: hash })
export const previewRequest = scope.extend({
  version, extractionId: hash, audience: id,
  edit: z.strictObject({
    body: z.string().max(64000).refine(s => s.trim().length > 0, 'Enter a nonempty draft.').optional(),
    citationIds: z.array(id).max(500).optional()
  }).optional()
})
export const operation = scope.extend({ operationId: hash })
export const confirm = operation.extend({ txHash: hash })
export const backupRequest = scope.extend({ version, password: z.string().min(1).max(1024) })
