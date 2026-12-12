import { bech32 } from '@scure/base'
import { bytesToHex, getAddress, hexToBytes, type Address } from 'viem'
import type { Identity } from '../../../packages/schema/index.ts'

export const toMe = (owner: Address) => bech32.encode('me', bech32.toWords(hexToBytes(owner)))
export function toEvm(input: string) {
  if (input.startsWith('0x')) return getAddress(input)
  const { prefix, words } = bech32.decode(input as `me1${string}`)
  const bytes = bech32.fromWords(words)
  if (prefix !== 'me' || bytes.length !== 20) throw Error('Expected a ME account or EVM address.')
  return getAddress(bytesToHex(bytes))
}

// Match the public Hub REST calls used by openmetaearth/meta-earth-js-sdk.
// A positive result only asserts an address association. No identity data is returned.
export type IdentityLookup = (owner: Address) => Promise<{identity:Identity; did?:string}>
export async function resolveIdentity(owner: Address, base?: string): ReturnType<IdentityLookup> {
  const meAddress = toMe(owner)
  const fallback: Identity = { address: owner, meAddress, status: 'unavailable' }
  if (!base) return {identity:fallback}
  const paths = {
    sub: '/metaearth/kyc/QuerySubAccountDidResponse?sub_account=',
    main: '/metaearth/did/did?address='
  }
  let failed = false
  for (const via of ['sub', 'main'] as const) {
    try {
      const response = await fetch(base.replace(/\/$/, '') + paths[via] + meAddress,
        { signal: AbortSignal.timeout(5000) })
      const json = await response.json() as {
        message?: string; info?: { did?: string; address?: string; sub_account?: string; subAccount?: string } | null
      }
      if (!response.ok) {
        if (!/DID not found|failed to get DID by sub-account/.test(json.message ?? '')) failed = true
        continue
      }
      if (!('info' in json)) { failed = true; continue }
      if (!json.info?.did) continue
      const linked = via === 'main' ? json.info.address : json.info.sub_account ?? json.info.subAccount
      if (linked !== meAddress) { failed = true; continue }
      return {identity:{address:owner,meAddress,status:'linked',via},did:json.info.did}
    } catch { failed = true }
  }
  return {identity:{ ...fallback, status: failed ? 'unavailable' : 'unlinked' }}
}

export async function lookupIdentity(owner:Address,base?:string):Promise<Identity> {
  return (await resolveIdentity(owner,base)).identity
}
