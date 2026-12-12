// Deploy without importing the user's personal key. Only use the ME test faucet.
import { existsSync, readFileSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { formatEther } from 'viem'
import { dataDir, env } from '../src/config.ts'
import { toMe } from '../src/identity.ts'
import { meTestnet, saveEvidence, setLocalRegistry } from './me-testnet.ts'
import { checkPair, maxCost, preparePair, runPair, type Pair } from './bootstrap-pair.ts'

const { client, chainId } = await meTestnet()
const path = join(dataDir, 'testnet-bootstrap-400.json')
const broadcast = process.argv[2] === '--submit'
if (!existsSync(path)) {
  if (broadcast || env.ME_REGISTRY) throw Error('No saved pair or another registry is configured.')
  const pair = await preparePair(client)
  writeFileSync(path, JSON.stringify(pair, null, 2), { flag: 'wx', mode: 0o600 })
}
const pair = JSON.parse(readFileSync(path, 'utf8')) as Pair
const { deploymentHash, writeHash } = await checkPair(client, pair)
const balance = await client.getBalance({ address: pair.owner })
console.log('ME testnet only. This address cannot be recovered. Never fund it with real assets.')
console.log({ chainId, faucet: toMe(pair.owner), owner: pair.owner, balanceMEC: formatEther(balance),
  upperBoundMEC: formatEther(maxCost), predictedRegistry: pair.registry })
if (!broadcast) {
  console.log('Use https://www.mec.me/en-US/faucet (Hub). Run with --submit after funding.')
} else {
  if (env.ME_REGISTRY && env.ME_REGISTRY.toLowerCase() !== pair.registry.toLowerCase()) {
    throw Error('A different registry is already configured. It will not be changed.')
  }
  console.log('Fixed transaction hashes:', deploymentHash, writeHash)
  const proof = await runPair(client, pair, registry => {
    console.log('Verified registry:', registry, 'Saved in local configuration:', setLocalRegistry(registry))
  })
  const saved = saveEvidence('probe-' + chainId + '-' + proof.registry + '-verified', proof)
  console.log('Verified receipt, event and root:', proof, 'Saved to', saved)
}
