import assert from 'node:assert/strict'
import { mkdirSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { dataDir } from '../src/config.ts'
import { rehearse } from './rehearse.ts'
import { runMeetings } from './scenario.ts'
import { publish } from './publish.ts'

const engine = process.argv.includes('--model') ? 'model' : 'fixture'
await rehearse(async (writer, reader) => {
  const scenario = await runMeetings(writer, reader, engine)
  const { scope, preview2, preview3, hashes, archive } = scenario
  const { refusal, receipt, result } = await publish(scenario)
  const network = await scenario.call('GET /health', undefined)
  assert.equal(network.mode, 'local')
  const output = join(dataDir, engine === 'model' ? 'rehearsal-model' : 'rehearsal-sample')
  mkdirSync(output, { recursive: true })
  const report = {
    mode: 'local', engine, note: 'Temporary Anvil chain. No ME transaction was broadcast.',
    scope, network, versionTransactions: hashes, extractions: scenario.evidence,
    versionRoots: (await scenario.call('GET /history', scope)).versions.map(v => v.root),
    oldDigest: preview2.digest, approvedDigest: preview3.digest,
    old: preview2.draft, restored: preview3.draft, refusal, approvalTx: receipt.txHash,
    samplePassword: archive.password, result
  }
  for (const [file, value] of Object.entries({
    'v2': archive.old, 'v3': archive.current, 'tampered': archive.changed,
    'receipt': receipt, 'report': report
  })) writeFileSync(join(output, file + '.json'), JSON.stringify(value, null, 2) + '\n')
  console.log('Two local services / Anvil / ' + engine)
  console.log('Three confirmed versions, historical archive, current import, modified archive rejected')
  console.log('v2:', preview2.draft.citations[0]?.quote)
  console.log('v3:', preview3.draft.citations[0]?.quote)
  console.log('Refusal:', refusal.code, 'at block', refusal.blockNumber)
  console.log('Approved once:', receipt.txHash, 'Receipt:', result.status)
  console.log('Local artifacts:', output)
}, process.argv.includes('--keep-open'))
