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
  const connection = { baseURL: env.MODEL_BASE_URL, key: env.MODEL_API_KEY, timeoutMs,
    fast: env.MODEL_FORMAT !== 'llama' && env.MODEL_THINKING === 'disabled' }
  return { ...connection, name: env.MODEL_NAME, llama: env.MODEL_FORMAT === 'llama',
    reviewer: env.MODEL_FORMAT !== 'llama' && env.REVIEW_MODEL_NAME ? { ...connection, name: env.REVIEW_MODEL_NAME } : undefined }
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
