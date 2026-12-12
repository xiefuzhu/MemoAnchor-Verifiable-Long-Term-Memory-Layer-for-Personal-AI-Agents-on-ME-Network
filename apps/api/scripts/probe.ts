// Run only after the signing wallet has deployed the registry. No private key is read here.
import { readFileSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { getAddress, type Hex } from 'viem'
import { bytecode, clientFor, Registry, type Commitment } from '../src/chain.ts'
import { dataDir, network } from '../src/config.ts'
import { hashOf, nonce } from '../src/hashing.ts'
import { hash } from '../src/input.ts'

const [who, deployTx, writeTx] = process.argv.slice(2)
if (!who || !deployTx) throw Error('Usage: npm run me:probe -- 0xOWNER DEPLOYMENT_HASH [WRITE_HASH]')
const owner = getAddress(who)
const deploymentHash = hash.parse(deployTx)
const { rpc, chainId } = network()
const client = clientFor(rpc)
if (await client.getChainId() !== chainId) throw Error('Unexpected network')
const [creation, deployed] = await Promise.all([
  client.getTransaction({ hash: deploymentHash }),
  client.getTransactionReceipt({ hash: deploymentHash })
])
const registry = deployed.contractAddress
if (deployed.status !== 'success' || !registry || creation.to || creation.input !== bytecode ||
    getAddress(creation.from) !== owner || creation.value || deployed.blockHash !== creation.blockHash) {
  throw Error('Expected a successful direct deployment of the pinned registry by the specified account.')
}
const chain = new Registry(client, { chainId, registry })
await chain.check()
console.log('Verified deployment. Use ME_REGISTRY=' + registry)
const prefix = join(dataDir, 'probe-' + chainId + '-' + registry)
const unsigned = prefix + '-request.json'
if (!writeTx) {
  const operationId = nonce()
  const agentId = 'connectivity-' + operationId.slice(2, 14)
  const commitment: Commitment = {
    owner, agentId, version: 1, operationId,
    root: hashOf('network-probe', { chainId, registry, owner, agentId, operationId })
  }
  const tx = await chain.preflight(commitment)
  const descriptor = { chainId, deploymentHash, commitment, method: 'eth_sendTransaction', params: [tx] }
  writeFileSync(unsigned, JSON.stringify(descriptor, null, 2))
  console.log('Unsigned request for the isolated connection test:', unsigned)
  console.log('Sign only the method and params using the deployment wallet. Repeat with WRITE_HASH as the last argument.')
} else {
  const request = JSON.parse(readFileSync(unsigned, 'utf8')) as { deploymentHash: Hex; commitment: Commitment }
  const c = request.commitment
  if (request.deploymentHash !== deploymentHash || c.owner !== owner || c.version !== 1 || c.digest) {
    throw Error('The saved request does not match the specified account and deployment.')
  }
  const confirmed = await chain.confirm(c, hash.parse(writeTx))
  if (!confirmed) throw Error('The write is still pending. Keep the same hash and retry.')
  const root = await chain.root(c, 1)
  if (root !== c.root) throw Error('Read-back mismatch')
  const report = { chainId, registry, deploymentHash, ...c, ...confirmed, readBack: root }
  writeFileSync(prefix + '-verified.json', JSON.stringify(report, null, 2))
  console.log('First write and independent read-back matched:', report)
}
