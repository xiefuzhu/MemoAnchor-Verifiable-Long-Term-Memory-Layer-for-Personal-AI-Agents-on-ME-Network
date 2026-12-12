import { existsSync, mkdirSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { getAddress, type Address } from 'viem'

const envFile = process.env.MEMO_ENV || fileURLToPath(new URL('../.env', import.meta.url))
if (existsSync(envFile)) process.loadEnvFile(envFile)
export const env = process.env
export function configuredModel() {
  if (!env.MODEL_BASE_URL || !env.MODEL_NAME) return undefined
  const timeoutMs = env.MODEL_TIMEOUT_MS ? Number(env.MODEL_TIMEOUT_MS) : undefined
  if (timeoutMs !== undefined && (!Number.isSafeInteger(timeoutMs) || timeoutMs < 1 || timeoutMs > 2147483647)) {
    throw Error('MODEL_TIMEOUT_MS must be a positive timer duration in milliseconds.')
  }
  return { baseURL: env.MODEL_BASE_URL, key: env.MODEL_API_KEY, timeoutMs:timeoutMs ?? 45000,
    name:env.MODEL_NAME, fast:env.MODEL_THINKING === 'disabled' }
}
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

export function listener() {
  const port=Number(env.PORT || 8787)
  const idleMs=Number(env.AGENT_IDLE_MS || 30_000)
  if (!Number.isInteger(port) || port<0 || port>65535) throw Error('Invalid PORT')
  if (!Number.isInteger(idleMs) || idleMs<1 || idleMs>2147483647) throw Error('Invalid AGENT_IDLE_MS')
  return {port,host:'127.0.0.1',idleMs}
}
