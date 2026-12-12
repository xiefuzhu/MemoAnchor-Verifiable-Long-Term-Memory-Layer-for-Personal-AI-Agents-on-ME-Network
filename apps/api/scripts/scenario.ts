import assert from 'node:assert/strict'
import { setTimeout as wait } from 'node:timers/promises'
import type { Extraction, Scope, Routes } from '../../../packages/schema/index.ts'
import meetings from '../../../fixtures/meetings.json' with { type: 'json' }
import { openBackup, seal } from '../src/backup.ts'

export function connect(base: string) {
  return async function request<K extends keyof Routes>(route: K, data: Routes[K][0]): Promise<Routes[K][1]> {
    const [method, path] = route.split(' ')
    const url = new URL(path, base)
    if (method === 'GET' && data) url.search = new URLSearchParams(data as Record<string, string>).toString()
    const res = await fetch(url, method === 'GET' ? {} : {
      method, headers: { 'content-type': 'application/json' }, body: JSON.stringify(data)
    })
    const result = await res.json() as any
    if (!res.ok) throw Object.assign(Error(result.message), result, { status: res.status })
    return result
  }
}

// One original proposal can be rendered against several memory versions.
// A scripted demonstration must not answer a human question on its own.
export function forVersion(call: ReturnType<typeof connect>, scope: Scope, enabled: boolean) {
  return async (proposal: Extraction, version: number) => {
    if (!enabled || proposal.engine === 'fixture') return proposal.extractionId
    let job = await call('POST /review/jobs', { ...scope, version, audience:'partners', extractionId:proposal.extractionId })
    while (job.status === 'running') {
      await wait(1000)
      job = await call('GET /review/jobs', { jobId: job.jobId })
    }
    if (job.status === 'failed') throw Error(job.error.code + ' in review job ' + job.jobId + '. ' + job.error.message)
    const { review } = await call('GET /extraction', { extractionId: job.extractionId })
    if (review?.status === 'needs_review') throw Error('Review the questions in the editor: ' + job.extractionId)
    return job.extractionId
  }
}

export async function runMeetings(writerUrl: string, readerUrl: string, engine: 'fixture' | 'model' = 'fixture') {
  const call = connect(writerUrl)
  const check = connect(readerUrl)
  const health = await call('GET /health', undefined)
  assert(health.mode === 'local' && health.demoOwner, 'Use a disposable local instance for the scripted rehearsal.')
  const scope: Scope = { owner: health.demoOwner, agentId: 'release-partners' }
  async function sign(operationId: Scope['owner']) {
    const op = { ...scope, operationId }
    const { txHash } = await call('POST /dev/send', op)
    const confirmation = await call('POST /confirm', { ...op, txHash })
    return { confirmation, txHash }
  }
  const evidence: Extraction[] = []
  for (const meeting of meetings) evidence.push(await call('POST /extract', { engine, meeting }))
  const [first, second] = evidence
  const reviewed = forVersion(call, scope, !!health.reviewModel)
  assert(first.actions.some(a => a.lineId === 'm1-u3' && a.owner === 'Sam' && a.due === 'Thursday'))
  assert(second.decisions.some(d => d.lineId === 'm2-u1'))
  assert(second.actions.some(a => a.lineId === 'm2-u2' && a.owner === 'Ben' && a.due === 'Monday'))
  assert(second.actions.some(a => a.lineId === 'm2-u3' && a.owner === 'Lin' && a.due === null),
    'Keep the promised task when the deadline is undecided')
  const v1 = await call('POST /versions', { ...scope, parent: 0, change: {
    kind: 'save', extractionId: await reviewed(first, 0), adopt: ['publicName','review'], remove: []
  } })
  const one = await sign(v1.operationId)
  assert.equal(one.confirmation.status, 'anchored')
  const v2 = await call('POST /versions', { ...scope, parent: 1, change: {
    kind: 'replay', extractionId: await reviewed(second, 1), adopt: ['groupByOwner'], remove: ['publicName']
  } })
  const two = await sign(v2.operationId)
  assert.equal(two.confirmation.status, 'anchored')
  const password = 'public-demo-only'
  const old = await call('POST /backup', { ...scope, version: 2, password })
  const input = { ...scope, audience: 'partners' }
  const preview2 = await call('POST /preview', { ...input, version: 2, extractionId: await reviewed(second, 2) })
  assert.match(JSON.stringify(preview2.draft), /Northstar/i)
  const oldOp = { ...scope, operationId: preview2.operationId }
  const preparedBefore = await call('POST /approve', oldOp)
  const v3 = await call('POST /versions', { ...scope, parent: 2,
    change: { kind: 'restore', ruleId: 'publicName', sourceVersion: 1 }
  })
  const three = await sign(v3.operationId)
  assert.equal(three.confirmation.status, 'anchored')
  const current = await call('POST /backup', { ...scope, version: 3, password })
  const readerBefore = await check('GET /history', scope)
  assert.equal(readerBefore.versions.length, 0)
  const historical = await check('POST /verify', { ...scope, backup: old, password, importCurrent: true })
  assert.equal(historical.status, 'historical')
  assert.equal(historical.rootMatches, true)
  assert.equal(historical.imported, false)
  assert.equal(historical.head, 3)
  const restored = await check('POST /verify', { ...scope, backup: current, password, importCurrent: true })
  assert.equal(restored.status, 'current')
  assert.equal(restored.imported, true)
  assert.equal(restored.canApprove, false)
  const modified = await openBackup(current, password)
  modified.versions[0].evidence!.meeting.lines[0].text = 'The codename is now public.'
  const changed = await seal(modified, password)
  const mismatch = await check('POST /verify', { ...scope, backup: changed, password, importCurrent: true })
  assert.equal(mismatch.status, 'mismatch')
  assert.equal((await check('GET /history', scope)).versions[2].root, v3.root)
  await assert.rejects(check('POST /verify', { ...scope, backup: old, password: 'invalid' }), { code: 'DECRYPT_FAILED' })
  const preview3 = await call('POST /preview', { ...input, version: 3, extractionId: await reviewed(second, 3) })
  assert.deepEqual(preview3.internal, preview2.internal)
  assert.equal(preview3.review?.proposalId ?? preview3.extractionId, preview2.review?.proposalId ?? preview2.extractionId)
  assert(preview3.applied.includes('groupByOwner'))
  assert.doesNotMatch(JSON.stringify(preview3.draft), /Northstar/i)
  assert.match(JSON.stringify(preview3.draft), /Autumn Release/)
  return { call, check, sign, scope, evidence, preview2, preview3, oldOp, preparedBefore,
    archive: { password, old, current, changed }, hashes: [one.txHash, two.txHash, three.txHash] }
}
