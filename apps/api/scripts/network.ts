import { env, network, registryAddress } from '../src/config.ts'
import { clientFor, Registry } from '../src/chain.ts'
import { toEvm, toMe, lookupIdentity } from '../src/identity.ts'

const { rpc, chainId } = network()
const client = clientFor(rpc)
if (await client.getChainId() !== chainId) throw Error('RPC chain ID differs from ME_CHAIN_ID')
console.log('EVM', { chainId, block: String(await client.getBlockNumber()) })
if (env.ME_REGISTRY) {
  const registry = registryAddress()
  await new Registry(client, { chainId, registry }).check()
  console.log('Registry runtime matched', registry)
}
if (process.argv[2]) {
  const address = toEvm(process.argv[2])
  const identity = await lookupIdentity(address, env.ME_REST_URL)
  console.log({ address, meAddress: toMe(address), balanceBaseUnits: String(await client.getBalance({address})),
    association: identity.status, via: identity.via })
  if (process.argv[2].startsWith('me1')) {
    console.log('The same address bytes do not prove EVM signing access. Compare with the account shown in your wallet.')
  }
}
