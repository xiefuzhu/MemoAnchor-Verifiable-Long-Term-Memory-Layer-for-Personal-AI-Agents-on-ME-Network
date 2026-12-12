// Run only after the signing wallet has deployed the registry. No private key is read here.
import { readFileSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { getAddress, type Hex } from 'viem'
import { clientFor, type Commitment } from '../src/chain.ts'
import { dataDir, network } from '../src/config.ts'
import { inspectDeployment, firstCommitment, verifyFirstWrite } from './registry-deployment.ts'
import { hash } from '../src/input.ts'

const [who, deployTx, writeTx] = process.argv.slice(2)
if (!who || !deployTx) throw Error('Usage: npm run me:probe -- 0xOWNER DEPLOYMENT_HASH [WRITE_HASH]')
const owner = getAddress(who)
const deploymentHash = hash.parse(deployTx)
const { rpc, chainId } = network()
const client = clientFor(rpc)
if (await client.getChainId() !== chainId) throw Error('Unexpected network')
const { chain, registry } = await inspectDeployment(client, chainId, owner, deploymentHash)
console.log('Verified deployment. Use ME_REGISTRY=' + registry)
const prefix = join(dataDir, 'probe-' + chainId + '-' + registry)
const unsigned = prefix + '-request.json'
if (!writeTx) {
  const commitment = firstCommitment(chainId, registry, owner, deploymentHash)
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
  const report = await verifyFirstWrite(chain, deploymentHash, c, hash.parse(writeTx))
  writeFileSync(prefix + '-verified.json', JSON.stringify(report, null, 2))
  console.log('First write and independent read-back matched:', report)
}
