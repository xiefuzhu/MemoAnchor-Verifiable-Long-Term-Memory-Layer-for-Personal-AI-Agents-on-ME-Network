import { z } from 'zod'
import { getAddress, isAddress } from 'viem'
import type { Hex } from '../../../packages/schema/index.ts'
import { toEvm } from './identity.ts'
export const hash = z.string().regex(/^0x[0-9a-fA-F]{64}$/).transform(s => s.toLowerCase() as Hex)

// Proof inputs retain original whitespace. Only normal user edits are trimmed.
const exactId = z.string().min(1).max(120)
const exactBody = z.string().min(1).max(32000)
const id = z.string().trim().pipe(exactId)
const body = z.string().trim().pipe(exactBody)
const version = z.number().int().positive().safe()
const iso = z.iso.datetime()
export const scope = z.object({ owner:z.string().refine(v=>isAddress(v)).transform(v=>getAddress(v)), agentId:id.refine(s => !/[\r\n]/.test(s)) })
const fields = z.object({id, title:id, body, tags:z.array(id), links:z.array(id)})
export const note = z.strictObject({id:exactId,title:exactId,body:exactBody,
  tags:z.array(exactId),links:z.array(exactId),updatedAt:iso,origin:z.literal('agent').optional()})
export const edit = scope.extend({note:fields.partial({id:true,tags:true,links:true})})
export const history = scope.extend({version:z.coerce.number().int().positive().safe().optional()})
export const recall = history.extend({q:body,includeProof:z.enum(['true','false']).transform(v=>v==='true').optional()})
export const diff = scope.extend({
  from:z.coerce.number().int().nonnegative().safe().optional(),
  to:z.coerce.number().int().positive().safe().optional()
})
export const remember = scope.extend({text:exactBody.refine(v=>v.trim().length>0)})
export const run = scope.extend({q:body,includeProof:z.boolean().optional()})
export const restore = scope.extend({version})
const proof = z.strictObject({
  root:hash,operationId:hash,txHash:hash,salt:hash,leafIndex:version,siblings:z.array(hash).min(1).max(52)
}).refine(p=>p.leafIndex<2**p.siblings.length)
export const check = restore.extend({notes:z.array(note).optional(),proof:proof.optional()})
  .refine(d=>!d.proof || d.notes?.length===1,{path:['notes']})
export const report = scope.extend({tool:id,summary:body,input:z.json(),output:z.json()})
export const actionRef = scope.extend({id:hash})
export const daEvidence = actionRef.extend({height:z.coerce.number().int().positive().safe().optional()})
export const operation = scope.extend({operationId:hash})
export const confirm = operation.extend({txHash:hash})
export const receipt = scope.extend({
  agentId:exactId,id:hash,tool:exactId,summary:exactBody,source:z.enum(['agent','reported']),at:iso,version,root:hash,
  inputHash:hash,outputHash:hash,salt:hash,digest:hash,txHash:hash.nullable()
})
export const snapshot = scope.extend({
  agentId:exactId,binding:hash.optional(),operationId:hash,version,parentRoot:hash,createdAt:iso,restoredFrom:version.nullable(),
  salt:hash,notes:z.array(note),root:hash,txHash:hash
})
export const portable = scope.extend({receipt,input:z.json().optional(),output:z.json().optional()})
export const bundle = scope.extend({
  chainId:z.number().int().positive(),registry:scope.shape.owner,
  versions:z.array(snapshot).min(1),actions:z.array(receipt)
})
export const password = z.string().min(1).max(1024)
// ME Pass can display the same Keccak account in either address format.
// Only login normalizes it. Existing signed documents must retain their exact bytes.
export const walletScope=scope.extend({owner:z.string().transform((value,ctx)=>{
  try {return toEvm(value)}
  catch {ctx.addIssue({code:'custom',message:'Invalid wallet address'});return z.NEVER}
})})
export const passPoll=z.object({authCode:z.string().min(1),pollToken:hash})
export const passCallback=z.object({
  code:z.string().min(1),accessToken:z.string().optional(),used:z.string().optional(),
  result:z.string().optional(),cancelResult:z.string().optional()
})
export const signIn = walletScope.extend({nonce:hash,signature:z.string().regex(/^0x[0-9a-fA-F]{130}$/).transform(s=>s as Hex)})
