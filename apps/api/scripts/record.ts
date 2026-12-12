import assert from 'node:assert/strict'
import { createTestClient, hexToBytes, http } from 'viem'
import { join } from 'node:path'
import { writeFileSync } from 'node:fs'
import { advance, exportMeeting, saveJSON } from './meeting.ts'
import { connect } from './scenario.ts'
import { rehearse } from './rehearse.ts'

// A self-contained local example for computers without a model, wallet or RPC.
// The state includes local blocks and receipts. There is no ME transaction here.
await rehearse(async (writer, _, local) => {
  const { owner, chain, rpc } = local
  const scope = { owner, agentId: 'release-partners' }
  const call = connect(writer)
  let step = await advance(writer, scope, chain.target)
  while (step.state.pending) {
    const { operationId, summary } = step.state.pending
    const draft = await call('GET /operation', { ...scope, operationId })
    assert(draft.status === 'draft')
    if (draft.kind === 'approval') assert.deepEqual(draft.preview, step.state.preview3)
    const { txHash } = await call('POST /dev/send', { ...scope, operationId })
    console.log(summary, txHash)
    step = await advance(writer, scope, chain.target, txHash)
  }
  const receipt = step.state.receipt!
  const download = await call('GET /receipt', { ...scope, operationId: receipt.approved.operationId })
  assert.deepEqual(download, receipt)
  const directory = await exportMeeting(writer, step.dir, step.state)
  const client = createTestClient({ mode: 'anvil', transport: http(rpc) })
  const state = await client.dumpState()
  writeFileSync(join(directory, 'anvil-state.gz'), hexToBytes(state))
  saveJSON(join(directory, 'local.json'), {
    origin: 'Disposable local Anvil, not ME Network', deploymentHash: local.deploymentHash,
    model: 'Local llama.cpp with operator-supplied GGUF'
  })
  console.log('Local-only checkpoint with three anchors and one approval:', directory)
})
