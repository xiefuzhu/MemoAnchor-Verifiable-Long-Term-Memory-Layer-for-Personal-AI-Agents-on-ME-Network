import { test } from 'node:test'
import assert from 'node:assert/strict'
import { keccak256, stringToHex } from 'viem'
import { startLocalChain } from '../scripts/local-chain.ts'
import { Problem } from '../src/errors.ts'

test('an intact historical root cannot authorize a new action attestation', async t => {
  const local = await startLocalChain()
  t.after(local.close)
  const { chain, send, owner, other } = local
  const hash = (s: string) => keccak256(stringToHex(s))
  const v1 = { owner, agentId: 'product', version: 1, root: hash('v1'), operationId: hash('save') }
  const v2 = { ...v1, version: 2, root: hash('v2'), operationId: hash('correct') }
  const stale = { ...v1, digest: hash('tool receipt'), operationId: hash('share') }
  const tx = await send(await chain.preflight(v1))
  assert.ok(await chain.confirm(v1, tx))
  assert.equal(await chain.head({owner: other, agentId:'product'}), 0)
  const wrong = await send(chain.transaction(v1), other)
  await assert.rejects(chain.confirm(v1, wrong), { code: 'TX_MISMATCH' })
  await chain.preflight(stale)
  await send(await chain.preflight(v2))
  assert.equal(await chain.root(v1, 1), v1.root)
  await assert.rejects(chain.preflight(stale), (e: unknown) =>
    e instanceof Problem && e.code === 'STALE_VERSION' && e.details.rootMatches === true && e.details.head === 2)
  await assert.rejects(chain.preflight({ ...stale, version: 2 }), { code: 'COMMITMENT_REJECTED' })
  const approved = { ...stale, version: 2, root: v2.root }
  const id = await send(await chain.preflight(approved))
  assert.ok(await chain.confirm(approved, id))
  await assert.rejects(chain.preflight(approved), { code: 'OPERATION_USED' })
  await assert.rejects(chain.confirm({ ...approved, digest: hash('other') }, id), { code: 'TX_MISMATCH' })
})
