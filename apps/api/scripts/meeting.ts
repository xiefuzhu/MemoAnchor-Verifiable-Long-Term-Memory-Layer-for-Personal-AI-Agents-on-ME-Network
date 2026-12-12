// Stateful facilitator for the two public fictional meetings. The caller signs
// each reviewed request in a wallet. This script only talks to the local API.
import assert from 'node:assert/strict'
import { existsSync, mkdirSync, readFileSync, renameSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { getAddress, type Hex } from 'viem'
import type {
  ApiError, ApprovalDraft, Extraction, Preview, Receipt, Scope, Target, VersionDraft
} from '../../../packages/schema/index.ts'
import meetings from '../../../fixtures/meetings.json' with { type: 'json' }
import { dataDir } from '../src/config.ts'
import { hashOf } from '../src/hashing.ts'
import { openBackup, seal } from '../src/backup.ts'
import { connect, forVersion } from './scenario.ts'

export const samplePassword = 'public-demo-only'
type Draft = VersionDraft | ApprovalDraft
type Session = Scope & Target & {
  extractions: Extraction[]; transactions: Hex[]; pending?: Draft
  preview2?: Preview; preview3?: Preview; initialApproval?: ApprovalDraft
  stale?: ApiError; receipt?: Receipt
}
export function saveJSON(file: string, data: unknown) {
  writeFileSync(file + '.tmp', JSON.stringify(data, null, 2) + '\n')
  renameSync(file + '.tmp', file)
}
export function folderFor(scope: Scope, target: Target) {
  return join(dataDir, 'meetings', hashOf('meeting-demo', { ...scope, ...target }).slice(2))
}
export async function advance(base: string, scope: Scope, target: Target, confirmedHash?: Hex) {
  const call = connect(base)
  const { owner, agentId } = scope
  const health = await call('GET /health', undefined)
  assert(health.chainId === target.chainId && health.registry === target.registry && !health.readOnly, 'Unexpected API target')
  const dir = folderFor(scope, target)
  mkdirSync(dir, { recursive: true })
  const path = join(dir, 'state.json')
  const state: Session = existsSync(path) ? JSON.parse(readFileSync(path, 'utf8')) :
    { ...scope, ...target, transactions: [], extractions: [] }
  assert(state.owner === owner && state.agentId === agentId && state.registry === target.registry && state.chainId === target.chainId)
  const persist = () => saveJSON(path, state)

  if (confirmedHash && !state.transactions.includes(confirmedHash)) {
    assert(state.pending, 'No pending transaction for that hash.')
    const body = { ...scope, operationId: state.pending.operationId, txHash: confirmedHash }
    const confirmation = await call('POST /confirm', body)
    if (confirmation.status === 'pending') throw Error('Receipt pending. Retry the same hash without signing again.')
    if (confirmation.status === 'delivered') {
      assert.equal(state.transactions.length, 3)
      assert.deepEqual(await call('POST /confirm', body), confirmation)
      state.receipt = confirmation.receipt
    } else {
      assert.equal(confirmation.version.version, state.transactions.length + 1)
      assert.equal(confirmation.version.root, state.pending.root)
    }
    state.transactions.push(confirmedHash)
    delete state.pending
    persist()
  }
  if (state.pending) return { dir, state }
  const history = await call('GET /history', scope)
  assert(history.head !== null, 'Chain unavailable. Retry without signing again.')
  assert.equal(history.head, Math.min(3, state.transactions.length), 'Use the original local database and a fresh agent ID.')
  assert.deepEqual(history.versions.map(v => v.txHash), state.transactions.slice(0, 3))
  if (state.receipt) {
    assert.equal(history.inbox.length, 1)
    assert.deepEqual(history.inbox[0], state.receipt)
    assert.deepEqual(state.receipt.delivered.draft, state.preview3?.draft)
    assert.doesNotMatch(JSON.stringify(state.receipt), /northstar/i)
    return { dir, state }
  }
  assert.equal(history.inbox.length, 0)
  while (state.extractions.length < meetings.length) {
    const meeting = meetings[state.extractions.length]
    const extraction = await call('POST /extract', { meeting, engine: 'model' })
    assert.deepEqual(extraction.meeting, meeting)
    assert.equal(extraction.engine, 'model')
    state.extractions.push(extraction)
    persist()
  }
  const [first, second] = state.extractions
  assert(first.actions.some(a => a.lineId === 'm1-u3' && a.owner === 'Sam' && a.due === 'Thursday'))
  assert(second.actions.some(a => a.lineId === 'm2-u2' && a.owner === 'Ben' && a.due === 'Monday'))
  assert(second.actions.some(a => a.lineId === 'm2-u3' && a.owner === 'Lin' && a.due === null))
  assert(second.decisions.some(d => d.lineId === 'm2-u1'))
  const reviewed = forVersion(call, scope, !!health.reviewModel)
  const preview = async (version: number) => call('POST /preview', { ...scope, version, extractionId: await reviewed(second, version), audience: 'partners' })
  if (history.head === 0) {
    state.pending = await call('POST /versions', { ...scope, parent: 0,
      change: { kind: 'save', extractionId: await reviewed(first, 0), adopt: ['publicName', 'review'], remove: [] } })
  } else if (history.head === 1) {
    state.pending = await call('POST /versions', { ...scope, parent: 1,
      change: { kind: 'replay', extractionId: await reviewed(second, 1), adopt: ['groupByOwner'], remove: ['publicName'] } })
  } else if (history.head === 2) {
    state.preview2 ??= await preview(2)
    assert.match(state.preview2.draft.body, /northstar/i)
    state.initialApproval = await call('POST /approve', { ...scope, operationId: state.preview2.operationId })
    state.pending = await call('POST /versions', { ...scope, parent: 2,
      change: { kind: 'restore', ruleId: 'publicName', sourceVersion: 1 } })
  } else {
    assert(state.preview2 && state.initialApproval)
    const op = { ...scope, operationId: state.preview2.operationId }
    try {
      await call('POST /approve', op)
      throw Error('Unexpected v2 acceptance')
    } catch (error) {
      const e = error as ApiError
      if (e.code !== 'STALE_VERSION' || e.version !== 2 || e.head !== 3 || !e.rootMatches || !e.revertData || !e.blockNumber) throw error
      assert.equal(e.call?.data, state.initialApproval.tx.data)
      state.stale = { ...e, message: e.message }
    }
    state.preview3 ??= await preview(3)
    assert.equal(state.preview2.review?.proposalId ?? state.preview2.extractionId, state.preview3.review?.proposalId ?? state.preview3.extractionId)
    assert.deepEqual(state.preview2.internal, state.preview3.internal)
    assert(state.preview3.applied.includes('groupByOwner'))
    assert.doesNotMatch(JSON.stringify(state.preview3.draft), /northstar/i)
    assert.match(state.preview3.draft.body, /Autumn Release/)
    state.pending = await call('POST /approve', { ...scope, operationId: state.preview3.operationId })
    assert.equal(state.pending.digest, state.preview3.digest)
  }
  const { tx, chainId } = state.pending
  assert.equal(chainId, target.chainId)
  assert.equal(getAddress(tx.from), owner)
  assert.equal(getAddress(tx.to), target.registry)
  assert.equal(tx.value, '0x0')
  persist()
  saveJSON(join(dir, 'request-' + (state.transactions.length + 1) + '.json'), {
    chainId, summary: state.pending.summary, method: 'eth_sendTransaction', params: [tx]
  })
  return { dir, state }
}

// Only export the allowlisted fictional sample. No personal transcripts or model configuration.
export async function exportMeeting(base: string, dir: string, s: Session) {
  const { owner, agentId, chainId, registry, preview2, preview3, stale, receipt } = s
  assert(preview2 && preview3 && stale && receipt && s.initialApproval?.salt && s.transactions.length === 4)
  assert.deepEqual(s.extractions.map(e => e.meeting), meetings)
  const call = connect(base)
  const bundle = (version: number) => call('POST /backup', { owner, agentId, version, password: samplePassword })
  const [v2, v3] = await Promise.all([bundle(2), bundle(3)])
  const changed = await openBackup(v3, samplePassword)
  assert.deepEqual(changed.versions.filter(v => v.evidence).map(v => v.evidence!.review?.proposalId ?? v.evidence!.extractionId),
    s.extractions.map(e => e.extractionId))
  const previewEvidence = preview3.review ? await Promise.all([preview2, preview3].map(p =>
    call('GET /extraction', { extractionId: p.extractionId }))) : undefined
  if (previewEvidence) assert(previewEvidence.every(e => e.review?.proposalId === s.extractions[1].extractionId))
  changed.versions[0].evidence!.meeting.lines[0].text = 'The codename is now public.'
  const tampered = await seal(changed, samplePassword)
  const alteredReceipt = structuredClone(receipt)
  alteredReceipt.delivered.draft.citations[0].quote += ' Changed after approval.'
  const summary = {
    format: 'memoanchor-meeting-evidence-v1', chainId, registry, owner, agentId,
    versionTransactions: s.transactions.slice(0, 3), approvalTransaction: s.transactions[3],
    extractionId: preview3.extractionId, oldPreview: preview2, oldSalt: s.initialApproval.salt,
    restoredPreview: preview3, stale, previewEvidence
  }
  const folder = join(dir, 'evidence')
  mkdirSync(folder, { recursive: true })
  for (const [name, data] of Object.entries({ v2, v3, tampered, receipt, 'receipt-altered': alteredReceipt, summary })) {
    saveJSON(join(folder, name + '.json'), data)
  }
  return folder
}
