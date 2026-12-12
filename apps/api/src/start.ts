import { join } from 'node:path'
import { PersonalAgent } from './agent.ts'
import { BaseError } from 'viem'
import { clientFor, Registry } from './chain.ts'
import { configuredModel, dataDir, env, listener, network, registryAddress } from './config.ts'
import { resolveIdentity } from './identity.ts'
import { passConfig } from './me-pass.ts'
import { createServer } from './server.ts'
import { Store } from './store.ts'
import { meGenesis } from '../scripts/me-testnet.ts'

const {rpc,chainId}=network()
if (chainId!==400) throw Error('This profile supports ME testnet only.')
const registry=registryAddress()
const chain=new Registry(clientFor(rpc),{chainId,registry},meGenesis)
try { await chain.check() } catch (error) {
  if (!(error instanceof BaseError)) throw error
  console.warn('ME RPC offline. Local edits are available, signed operations require reconnection.')
}
const {idleMs,...listen}=listener()
const store=new Store(join(dataDir,'personal-'+chainId+'-'+registry+'.sqlite'))
const agent=new PersonalAgent(store,chain,configuredModel())
const api=createServer(agent,{idleMs,mePass:passConfig(env),lookup:owner=>resolveIdentity(owner,env.ME_REST_URL)})
api.addHook('onClose',async()=>store.close())
for (const signal of ['SIGINT','SIGTERM'] as const) process.once(signal,()=>void api.close())
console.log('MemoAnchor ME testnet',chainId,registry,await api.listen(listen))
