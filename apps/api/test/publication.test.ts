import { test } from 'node:test'
import assert from 'node:assert/strict'
import { mkdtempDisposableSync } from 'node:fs'
import { join } from 'node:path'
import { tmpdir } from 'node:os'
import meetings from '../../../fixtures/meetings.json' with { type: 'json' }
import { startLocalChain } from '../scripts/local-chain.ts'
import { connect } from '../scripts/scenario.ts'
import { Agent } from '../src/agent.ts'
import { createServer } from '../src/server.ts'
import { Store } from '../src/store.ts'

test('an audience-specific edit survives restart and only the approved draft reaches the inbox', async t => {
  const dir = mkdtempDisposableSync(join(tmpdir(), 'memoanchor-draft-'))
  const local = await startLocalChain()
  const scope = { owner: local.owner, agentId: 'product' }
  async function start() {
    const db = new Store(join(dir.path, 'draft.sqlite'))
    const app = createServer({ agent: new Agent(db, local.chain), local })
    app.addHook('onClose', async () => db.close())
    const url = await app.listen({ host: '127.0.0.1', port: 0 })
    return { app, call: connect(url) }
  }
  let { app, call } = await start()
  t.after(async () => { await app.close(); local.close(); dir.remove() })
  const first = await call('POST /extract', { meeting: meetings[0], engine: 'fixture' })
  const second = await call('POST /extract', { meeting: meetings[1], engine: 'fixture' })
  const v = await call('POST /versions', { ...scope, parent: 0, change: {
    kind: 'save', extractionId: first.extractionId, adopt: ['publicName','review'], remove: [],
    audiences: { publicName: ['Partners'] }
  } })
  const save = { ...scope, operationId: v.operationId }
  const saved = await call('POST /dev/send', save)
  assert.equal((await call('POST /confirm', { ...save, ...saved })).status, 'anchored')
  const input = { ...scope, version: 1, extractionId: second.extractionId, audience: 'partners' }
  const staff = await call('POST /preview', { ...input, audience: 'staff' })
  assert.match(staff.draft.body, /Northstar/)
  const original = await call('POST /preview', input)
  await assert.rejects(call('POST /preview', { ...input, edit: { citationIds: ['m1-u1'] } }), { code: 'UNKNOWN_CITATION' })
  const edited = await call('POST /preview', { ...input, edit: { body: 'NORTHSTAR preview on Tuesday.', citationIds: ['m2-u1'] } })
  assert.notEqual(edited.operationId, original.operationId)
  assert.notEqual(edited.digest, original.digest)
  assert.equal(edited.draft.body, 'Autumn Release preview on Tuesday.')
  assert.deepEqual(edited.draft.citations, [original.draft.citations[0]])
  const op = { ...scope, operationId: edited.operationId }
  const prepared = await call('POST /approve', op)
  await app.close()
  ;({ app, call } = await start())
  assert.deepEqual(await call('GET /operation', op), { status: 'draft', kind: 'approval', operationId: op.operationId, preview: edited })
  assert.deepEqual(await call('POST /approve', op), prepared)
  assert.deepEqual(await call('GET /extraction', { extractionId: input.extractionId }), second)
  await assert.rejects(call('GET /receipt', op), { code: 'NO_RECEIPT' })
  const sent = await call('POST /dev/send', op)
  await assert.rejects(call('POST /confirm', { ...scope, operationId: original.operationId, ...sent }), { code: 'TX_MISMATCH' })
  const completed = await call('POST /confirm', { ...op, ...sent })
  assert(completed.status === 'delivered')
  assert.deepEqual(await call('GET /operation', op), completed)
  assert.deepEqual(await call('GET /receipt', op), completed.receipt)
  assert.doesNotMatch(JSON.stringify(completed.receipt), /northstar|"edit"/i)
  assert.equal((await call('POST /verify', { ...scope, receipt: completed.receipt })).status, 'verified')
  await assert.rejects(call('GET /receipt', { ...op, agentId: 'another-project' }), { code: 'NO_RECEIPT' })
})
