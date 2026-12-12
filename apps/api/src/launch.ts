import { join } from 'node:path'
import { env, dataDir } from './config.ts'
import type { Registry } from './chain.ts'
import { Agent } from './agent.ts'
import { Store } from './store.ts'
import { createServer, type ServerOptions } from './server.ts'

export async function launch(chain: Registry, local?: ServerOptions['local']) {
  const port = Number(env.PORT || 8787)
  const readOnly = env.READ_ONLY === '1'
  const { chainId, registry } = chain.target
  const database = local ? ':memory:' : join(dataDir, [chainId,registry,readOnly ? 'reader' : 'writer'].join('-') + '.sqlite')
  const store = new Store(database)
  const app = createServer({
    agent: new Agent(store, chain), local, readOnly,
    rest: local ? undefined : env.ME_REST_URL, webOrigin: env.WEB_ORIGIN,
    model: env.MODEL_BASE_URL && env.MODEL_NAME
      ? { baseURL: env.MODEL_BASE_URL, name: env.MODEL_NAME, key: env.MODEL_API_KEY, llama: env.MODEL_FORMAT === 'llama' } : undefined
  })
  app.addHook('onClose', async () => store.close())
  const url = await app.listen({ host: '127.0.0.1', port })
  console.log(local ? 'Disposable Anvil session' : 'Configured ME registry', url, chain.target)
  return app
}
