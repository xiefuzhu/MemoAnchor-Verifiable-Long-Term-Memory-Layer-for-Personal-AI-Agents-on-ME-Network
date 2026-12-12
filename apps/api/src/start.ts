import { network, registryAddress } from './config.ts'
import { Registry, clientFor } from './chain.ts'
import { launch } from './launch.ts'

const { rpc, chainId } = network()
const chain = new Registry(clientFor(rpc), { chainId, registry: registryAddress() })
await chain.check()
const server = await launch(chain)
for (const signal of ['SIGINT', 'SIGTERM'] as const) process.once(signal, () => server.close())
