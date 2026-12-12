// Public verification only. Requires neither wallet access nor private meeting records.
import assert from 'node:assert/strict'
import { getAddress, keccak256 } from 'viem'
import { bytecode } from '../src/chain.ts'
import { env } from '../src/config.ts'
import { hash } from '../src/input.ts'
import artifact from '../../../contracts/MemoryRegistry.json' with { type: 'json' }
import record from '../../../contracts/evidence/me-testnet-deployment.json' with { type: 'json' }
import { firstCommitment, inspectDeployment, verifyFirstWrite } from './registry-deployment.ts'
import { meTestnet } from './me-testnet.ts'

const { client, chainId } = await meTestnet({
  rpc: env.ME_RPC_URL || 'http://118.175.0.249:8545', chainId: record.chainId
})
const deploymentHash = hash.parse(record.deploymentHash)
const writeHash = hash.parse(record.txHash)
const owner = getAddress(record.owner)
const { registry, chain, deploymentBlock } = await inspectDeployment(client, chainId, owner, deploymentHash)
assert.equal(getAddress(registry), record.registry)
assert.equal(deploymentBlock, record.deploymentBlock)
assert.equal(keccak256(bytecode), record.creationCodeHash)
assert.equal(artifact.runtimeHash, record.runtimeHash)
const expected = firstCommitment(chainId, registry, owner, deploymentHash)
const proof = await verifyFirstWrite(chain, deploymentHash, expected, writeHash)
for (const [key, value] of Object.entries(proof)) assert.equal(value, record[key as keyof typeof record], key)
assert.equal(await chain.head(expected), 1)
console.log('ME EVM', chainId, proof.registry, 'creation, runtime, Anchored event and root matched.')

type Attribute = { key: string; value: string }
type Event = { type: string; attributes: Attribute[] }
async function checkHub(id: string, expectedHash: string, height: string, blockHash: string, gasUsed: string) {
  const url = 'https://beta-hub-1317.explorer-testnet.me/cosmos/tx/v1beta1/txs/' + id
  const [res, block] = await Promise.all([
    fetch(url, { signal: AbortSignal.timeout(15000) }), client.getBlock({ blockNumber: BigInt(height) })
  ])
  assert(res.ok, 'ME Hub returned HTTP ' + res.status)
  const tx = (await res.json()).tx_response
  assert.equal(block.hash, blockHash)
  assert.equal(tx.code, 0)
  assert.equal(tx.txhash, id)
  assert.equal(tx.gas_used, gasUsed)
  assert.equal(tx.height, height)
  assert(tx.events.some((e: Event) => e.type === 'ethereum_tx' &&
    e.attributes.some(a => a.key === 'ethereumTxHash' && a.value === expectedHash)))
  return { height, time: tx.timestamp, url }
}
const rows = await Promise.all([
  checkHub(record.deploymentHubTx, deploymentHash, deploymentBlock, record.deploymentBlockHash, record.deployGasUsed),
  checkHub(record.anchorHubTx, writeHash, proof.blockNumber, record.writeBlockHash, record.writeGasUsed)
])
for (const row of rows) console.log('ME Hub', row.height, row.time, row.url)
console.log('Verified signed connectivity anchor', proof.readBack)
