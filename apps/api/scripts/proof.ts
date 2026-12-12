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
import { checkHub } from './hub.ts'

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

const rows = await Promise.all([
  checkHub(client, deploymentHash, record.deploymentHubTx),
  checkHub(client, writeHash, record.anchorHubTx)
])
assert.deepEqual(rows.map(r => [r.height, r.blockHash, r.gasUsed]), [
  [deploymentBlock, record.deploymentBlockHash, record.deployGasUsed],
  [proof.blockNumber, record.writeBlockHash, record.writeGasUsed]
])
for (const [i, row] of rows.entries()) {
  const { chargedUmec, refundedUmec, feeTestMEC } = row
  assert.deepEqual({ chargedUmec, refundedUmec, feeTestMEC }, i === 0 ? record.deployFee : record.anchorFee)
  console.log('ME Hub', row.height, row.time, feeTestMEC, 'test MEC after refund', row.source)
}
console.log('Verified signed connectivity anchor', proof.readBack)
