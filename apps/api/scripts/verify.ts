import { readFileSync } from 'node:fs'
import { env, network, registryAddress } from '../src/config.ts'
import { Registry, clientFor } from '../src/chain.ts'
import { Agent } from '../src/agent.ts'
import { Store } from '../src/store.ts'
import { verifyBackup, verifyBackupInput } from '../src/backup.ts'
import { verifyReceipt, verifyReceiptInput } from '../src/receipt.ts'
import { toEvm } from '../src/identity.ts'

const [path, address, agentId] = process.argv.slice(2)
if (!path || !address || !agentId) throw Error('Usage: npm run me:verify -- FILE EXPECTED_WALLET AGENT_ID')
const owner = toEvm(address)
const { rpc, chainId } = network()
const chain = new Registry(clientFor(rpc), { chainId, registry: registryAddress() })
const file = JSON.parse(readFileSync(path, 'utf8'))
const db = new Store(':memory:')
try {
  const result = file.format === 'memoanchor-receipt-v1'
    ? await verifyReceipt(chain, verifyReceiptInput.parse({ owner, agentId, receipt: file }))
    : await verifyBackup(new Agent(db, chain), verifyBackupInput.parse({
        owner, agentId, backup: file, password: env.BACKUP_PASSWORD
      }), true)
  console.log(JSON.stringify({ ...result, versions: undefined }, null, 2))
  if (result.status === 'mismatch' || result.status === 'unavailable') process.exitCode = 1
} finally { db.close() }
