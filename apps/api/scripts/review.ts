import assert from 'node:assert/strict'
import { existsSync, readFileSync } from 'node:fs'
import { join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import { bytesToHex, createTestClient, getAddress, http, numberToHex, type Hex } from 'viem'
import { foundry } from 'viem/chains'
import type { ApiError, Extraction, Preview, Receipt, Scope, Target } from '../../../packages/schema/index.ts'
import deployment from '../../../contracts/evidence/me-testnet-deployment.json' with { type: 'json' }
import meetings from '../../../fixtures/meetings.json' with { type: 'json' }
import { Agent } from '../src/agent.ts'
import { openBackup } from '../src/backup.ts'
import { Registry, abi } from '../src/chain.ts'
import { env } from '../src/config.ts'
import { Problem } from '../src/errors.ts'
import { approvalDigest, buildPreview } from '../src/memory.ts'
import { createServer } from '../src/server.ts'
import { Store } from '../src/store.ts'
import { startAnvil } from './local-chain.ts'
import { meTestnet } from './me-testnet.ts'
import { samplePassword, saveJSON } from './meeting.ts'
import { checkHub } from './hub.ts'
import { inspectDeployment } from './registry-deployment.ts'
import { connect } from './scenario.ts'

type Summary = Scope & Target & {
  format: string; versionTransactions: Hex[]; approvalTransaction: Hex; extractionId: Hex
  previewEvidence?: Extraction[]; oldPreview: Preview; oldSalt: Hex; restoredPreview: Preview; stale: ApiError
}
const me = process.argv.includes('--me')
const latest = me && process.argv.includes('--latest')
const serve = process.argv.includes('--serve')
const mode = me ? 'me' : 'anvil'
const input = process.argv.indexOf('--dir')
const folder = input > 0 ? resolve(process.argv[input + 1]) :
  fileURLToPath(new URL('../../../fixtures/review/' + mode + '/', import.meta.url))
const load = (file: string) => JSON.parse(readFileSync(join(folder, file + '.json'), 'utf8'))
const summary: Summary = load('summary')
assert.equal(summary.format, 'memoanchor-meeting-evidence-v1')
assert.equal(summary.chainId, me ? deployment.chainId : foundry.id)
const scope = { owner: getAddress(summary.owner), agentId: summary.agentId }
const target = { chainId: summary.chainId, registry: getAddress(summary.registry) }
const local = me ? undefined : await startAnvil()
const db = new Store(':memory:')
let closeServer: (() => Promise<void>) | undefined
try {
  const client = local?.client ?? (await meTestnet({
    rpc: env.ME_RPC_URL || 'http://118.175.0.249:8545', chainId: deployment.chainId
  })).client
  if (local) {
    const test = createTestClient({ mode: 'anvil', transport: http(local.rpc) })
    await test.loadState({ state: bytesToHex(readFileSync(join(folder, 'anvil-state.gz'))) })
    const created = await inspectDeployment(client, foundry.id, scope.owner, load('local').deploymentHash)
    assert.equal(created.chain.target.registry, target.registry)
  } else {
    assert.equal(target.registry, deployment.registry)
  }
  const chain = new Registry(client, target)
  const agent = new Agent(db, chain)
  const app = createServer({
    agent, readOnly: true, webOrigin: env.WEB_ORIGIN, mode: local ? 'local' : 'me',
    rest: me ? env.ME_REST_URL || 'https://beta-hub-1317.explorer-testnet.me' : undefined
  })
  const files = ['summary', 'v2', 'v3', 'tampered', 'receipt', 'receipt-altered']
  if (me) for (const name of ['transactions', 'window']) {
    if (existsSync(join(folder, name + '.json'))) files.push(name)
  }
  if (serve) for (const name of files) app.get('/review/' + name + '.json', async () => load(name))
  closeServer = () => app.close()
  const url = await app.listen({ host: '127.0.0.1', port: serve ? Number(env.REVIEW_PORT || 8788) : 0 })
  const call = connect(url)
  console.log(me ? 'ME Hub testnet / signed meeting' : 'LOCAL ONLY / restored Anvil checkpoint')
  console.log('Account', scope.owner, 'Agent', scope.agentId, 'Registry', target.registry)
  const verifyPack = (name: string) => call('POST /verify', {
    ...scope, backup: load(name), password: samplePassword, importCurrent: true
  })
  assert.equal((await call('GET /history', scope)).versions.length, 0)
  const old = await verifyPack('v2')
  assert('rootMatches' in old && old.status === 'historical' && old.rootMatches &&
    !old.imported && !old.canApprove && old.version === 2 && old.head === 3, JSON.stringify(old))
  console.log('v2    HISTORICAL    root matches, current version 3, import refused')
  const current = await verifyPack('v3')
  assert('rootMatches' in current && current.status === 'current' && current.rootMatches &&
    current.imported && !current.canApprove && current.version === 3, JSON.stringify(current))
  console.log('v3    CURRENT       imported in a clean reader, signing disabled')
  const altered = await verifyPack('tampered')
  assert('imported' in altered && altered.status === 'mismatch' && !altered.imported)
  console.log('edit  MISMATCH      decrypted successfully, import refused')
  const versions = db.versions(scope)
  assert.deepEqual(versions.map(v => v.txHash), summary.versionTransactions)
  assert.deepEqual(versions.filter(v => v.evidence).map(v => v.evidence!.meeting), meetings)
  assert(versions.filter(v => v.evidence).every(v => v.evidence!.engine === 'model'))
  for (const e of summary.previewEvidence ?? []) db.saveExtraction(e)
  assert.equal(summary.restoredPreview.extractionId, summary.extractionId)
  const oldPlain = await openBackup(load('v2'), samplePassword)
  assert.deepEqual(oldPlain.versions, versions.slice(0, 2))
  for (const [index, preview] of [[1, summary.oldPreview], [2, summary.restoredPreview]] as const) {
    const v = versions[index]
    const extracted = db.extraction(preview.extractionId)
    assert.deepEqual(extracted.meeting, meetings[1])
    assert.equal(extracted.review?.proposalId ?? extracted.extractionId,
      versions[1].evidence?.review?.proposalId ?? versions[1].evidence?.extractionId)
    const rebuilt = buildPreview({ ...scope, version: v.version, audience: 'partners', extractionId: preview.extractionId }, v, extracted).preview
    assert.deepEqual(preview, { ...rebuilt, operationId: preview.operationId, digest: preview.digest })
  }
  const previous = summary.oldPreview
  const fixed = summary.restoredPreview
  const { applied: oldRules, internal: oldInternal, disclosure: oldNotes, review: oldReview, needsDecision: oldDecision, reviewDecision: oldChoice, digest: oldDigest, ...oldCopy } = previous
  assert.equal(approvalDigest(oldCopy, summary.oldSalt), oldDigest)
  assert.deepEqual(previous.internal, fixed.internal)
  assert.match(previous.draft.body, /Northstar/i)
  assert(fixed.applied.includes('groupByOwner') && fixed.applied.includes('publicName'))
  const stale = summary.stale
  const request = { ...scope, version: 2, root: previous.root, operationId: previous.operationId, digest: previous.digest }
  const recorded = me ? BigInt(stale.blockNumber!) : undefined
  const at = latest ? await client.getBlockNumber() : recorded
  assert.equal(await client.readContract({
    address: target.registry, abi, functionName: 'used', args: [scope.owner, previous.operationId], blockNumber: at
  }), false)
  assert.deepEqual({ ...chain.transaction(request), blockNumber: stale.blockNumber }, stale.call)
  await assert.rejects(chain.preflight(request, at), (e: unknown) => e instanceof Problem &&
    e.code === 'STALE_VERSION' && e.details.version === 2 && e.details.head === 3 &&
    e.details.rootMatches === true && e.details.revertData === stale.revertData)
  console.log('v2    REJECTED      StaleVersion(2, 3), eth_call, no broadcast')
  const receipt: Receipt = load('receipt')
  assert.equal(receipt.txHash, summary.approvalTransaction)
  const { internal, applied, disclosure, review, needsDecision, reviewDecision, digest, ...publication } = fixed
  assert.deepEqual(receipt.approved, publication)
  assert.equal(receipt.digest, digest)
  assert.doesNotMatch(JSON.stringify(receipt), /northstar/i)
  const good = await call('POST /verify', { ...scope, receipt })
  assert('approvedMatches' in good && good.status === 'verified' && good.approvedMatches && good.deliveryMatches)
  console.log('v3    VERIFIED      Approved event, approved copy and delivered copy match')
  const bad = await call('POST /verify', { ...scope, receipt: load('receipt-altered') })
  assert('approvedMatches' in bad && bad.status === 'mismatch' && bad.approvedMatches && !bad.deliveryMatches)
  console.log('edit  MISMATCH      approval intact, delivered quote changed')
  console.log('First public citation:', receipt.delivered.draft.citations[0].quote)
  console.log('Approval', receipt.txHash)
  if (me) {
    const saved = existsSync(join(folder, 'transactions.json')) ? load('transactions') : undefined
    const hashes = [...summary.versionTransactions, receipt.txHash]
    const checked = await Promise.all(hashes.map((hash, i) => checkHub(client, hash, saved?.[i]?.hubHash)))
    const rows = checked.map(({ source, ...row }, i) => {
      console.log(i === 3 ? 'Approval' : 'v' + (i + 1), row.height, row.feeTestMEC, 'test MEC', source)
      return { ...row, hubRpcUrl: 'https://beta-hub-26657.explorer-testnet.me/tx?hash=0x' + row.hubHash }
    })
    assert(BigInt(rows[2].height) <= recorded! && recorded! < BigInt(rows[3].height))
    if (saved) assert.deepEqual(rows, saved)
    if (latest) {
      console.log('Current state only at', String(at), '· historical calls were not replayed')
    } else {
      // Reuse the sender, operation, root and digest that just reverted.
      // A successful call one version earlier isolates the cause of the refusal.
      const before = BigInt(rows[1].height)
      const tx = chain.transaction(request)
      const [earlier, earlierHead, afterBlock] = await Promise.all([
        client.request({ method: 'eth_call', params: [tx, numberToHex(before)] }),
        chain.head(scope, before), client.getBlock({ blockNumber: at! })
      ])
      assert.equal(earlier, '0x')
      assert.equal(earlierHead, 2)
      const window = {
        chainId: target.chainId, method: 'eth_call', broadcast: false, transaction: tx,
        before: { height: rows[1].height, blockTag: numberToHex(before), blockHash: rows[1].blockHash, head: 2, result: earlier },
        after: { height: String(at), blockTag: numberToHex(at!), blockHash: afterBlock.hash, head: 3,
          historicalRootMatches: true, operationUsed: false, error: 'StaleVersion(2, 3)', revertData: stale.revertData }
      }
      if (existsSync(join(folder, 'window.json'))) assert.deepEqual(window, load('window'))
      console.log('Identical v2 call passed at', rows[1].height, 'and reverted at', String(at))
      if (process.argv.includes('--save-hub')) {
        saveJSON(join(folder, 'transactions.json'), rows)
        saveJSON(join(folder, 'window.json'), window)
      }
    }
  }
  if (serve) {
    console.log('Independent reader:', url, 'Sample input:', url + '/review/summary.json')
    await new Promise<void>(resolve => {
      process.once('SIGINT', () => resolve())
      process.once('SIGTERM', () => resolve())
    })
  }
} finally {
  await closeServer?.()
  db.close()
  local?.close()
}
