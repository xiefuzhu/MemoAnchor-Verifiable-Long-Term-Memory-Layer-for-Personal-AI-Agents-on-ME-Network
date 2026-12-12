import assert from 'node:assert/strict'
import type { ApiError } from '../../../packages/schema/index.ts'
import type { runMeetings } from './scenario.ts'

export async function publish(s: Awaited<ReturnType<typeof runMeetings>>) {
  const { call, check, scope, preview3, oldOp, preparedBefore, sign } = s
  let refusal: ApiError | undefined
  try {
    await call('POST /approve', oldOp)
  } catch (e) {
    refusal = e as ApiError
  }
  assert(refusal && refusal.code === 'STALE_VERSION' && refusal.version === 2 && refusal.head === 3)
  assert(refusal.rootMatches && refusal.revertData && refusal.blockNumber)
  assert.equal(preparedBefore.version, 2)
  assert.equal((await call('GET /history', scope)).inbox.length, 0)
  const op = { ...scope, operationId: preview3.operationId }
  const current = await call('POST /approve', op)
  assert.equal(current.digest, preview3.digest)
  const { confirmation, txHash } = await sign(op.operationId)
  assert.equal(confirmation.status, 'delivered')
  const retried = await call('POST /confirm', { ...op, txHash })
  assert.deepEqual(retried, confirmation)
  const { inbox } = await call('GET /history', scope)
  assert.equal(inbox.length, 1)
  const receipt = inbox[0]
  assert.deepEqual(receipt.delivered.draft, preview3.draft)
  const result = await check('POST /verify', { ...scope, receipt })
  assert.equal(result.status, 'verified')
  const modified = structuredClone(receipt)
  modified.delivered.draft.citations[0].quote += ' Changed after approval.'
  const tampered = await check('POST /verify', { ...scope, receipt: modified })
  assert.equal(tampered.status, 'mismatch')
  assert('approvedMatches' in tampered && tampered.approvedMatches && !tampered.deliveryMatches)
  return { refusal, receipt, result }
}
