import { existsSync, readFileSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { formatEther, keccak256, type Address, type PublicClient } from 'viem'
import artifact from '../../../contracts/MemoryRegistry.json' with { type: 'json' }
import { bytecode, clientFor } from '../src/chain.ts'
import { dataDir, env, network } from '../src/config.ts'
import { toMe } from '../src/identity.ts'

// First canonical EVM block returned by the ME SDK test endpoint. Chain id 400 alone
// is shared by other EVM networks. Do not add an unknown network silently.
export const meGenesis = '0xbb89ccca061f6a5353393ae17c6ea1d66c3fd1e40aaac2ab3fe71e5afc09fd9a'

export async function meTestnet(config = network()) {
  const { rpc, chainId } = config
  const client = clientFor(rpc)
  if (chainId !== 400 || await client.getChainId() !== chainId ||
      (await client.getBlock({ blockNumber: 1n })).hash !== meGenesis) {
    throw Error('Expected ME testnet, EVM 400. Check the network and genesis block before deploying.')
  }
  return { client, chainId }
}

export async function quote(client: PublicClient, owner: Address) {
  const [balance, gas, price, result] = await Promise.all([
    client.getBalance({ address: owner }), client.estimateGas({ account: owner, data: bytecode }),
    client.getGasPrice(), client.call({ account: owner, data: bytecode })
  ])
  if (!result.data || keccak256(result.data) !== artifact.runtimeHash) throw Error('Simulation runtime mismatch.')
  return {
    owner, meAddress: toMe(owner), balance: formatEther(balance), gas: String(gas),
    fee: formatEther(gas * price), sufficient: balance >= gas * price,
    runtimeHash: artifact.runtimeHash, request: { from: owner, data: bytecode, value: '0x0' }
  }
}

// Only a verified deployment may populate a previously empty local setting.
export function setLocalRegistry(registry: Address) {
  const path = env.MEMO_ENV || fileURLToPath(new URL('../.env', import.meta.url))
  if (!existsSync(path)) return false
  const before = readFileSync(path, 'utf8')
  const line = /^ME_REGISTRY=[ \t]*\r?$/m
  if (!line.test(before) || env.ME_REGISTRY) return env.ME_REGISTRY?.toLowerCase() === registry.toLowerCase()
  writeFileSync(path, before.replace(line, match => 'ME_REGISTRY=' + registry + (match.endsWith('\r') ? '\r' : '')))
  env.ME_REGISTRY = registry
  return true
}

export function saveEvidence(filename: string, value: unknown) {
  const path = join(dataDir, filename + '.json')
  writeFileSync(path, JSON.stringify(value, null, 2) + '\n')
  return path
}
