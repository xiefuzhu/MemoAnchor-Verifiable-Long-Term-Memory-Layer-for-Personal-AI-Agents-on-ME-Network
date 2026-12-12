import { existsSync, mkdirSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { getAddress, type Address } from 'viem'

const envFile = process.env.MEMO_ENV || fileURLToPath(new URL('../.env', import.meta.url))
if (existsSync(envFile)) process.loadEnvFile(envFile)
export const env = process.env
export const dataDir = fileURLToPath(new URL('../.local/', import.meta.url))
mkdirSync(dataDir, { recursive: true })

export function network() {
  const rpc = env.ME_RPC_URL
  const chainId = Number(env.ME_CHAIN_ID)
  if (!rpc || !Number.isSafeInteger(chainId) || chainId < 1) {
    throw Error('Set ME_RPC_URL and ME_CHAIN_ID in apps/api/.env')
  }
  return { rpc, chainId }
}

export function registryAddress(): Address {
  if (!env.ME_REGISTRY) throw Error('Set ME_REGISTRY to the deployed MemoryRegistry address.')
  return getAddress(env.ME_REGISTRY)
}
