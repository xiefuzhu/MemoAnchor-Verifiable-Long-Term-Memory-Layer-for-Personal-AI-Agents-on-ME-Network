import { Agent } from '../src/agent.ts'
import { Registry, clientFor } from '../src/chain.ts'
import { createServer } from '../src/server.ts'
import { Store } from '../src/store.ts'
import { env } from '../src/config.ts'
import { startLocalChain } from './local-chain.ts'

export async function rehearse<T>(run: (writer: string, reader: string) => Promise<T>) {
  const local = await startLocalChain()
  const db = new Store(':memory:')
  const blank = new Store(':memory:')
  const independent = new Registry(clientFor(local.rpc), local.chain.target)
  const writer = createServer({ agent: new Agent(db, local.chain), local,
    model: env.MODEL_BASE_URL && env.MODEL_NAME ?
      { baseURL: env.MODEL_BASE_URL, name: env.MODEL_NAME, key: env.MODEL_API_KEY, llama: env.MODEL_FORMAT === 'llama' } : undefined })
  const reader = createServer({ agent: new Agent(blank, independent), local, readOnly: true })
  try {
    const writerUrl = await writer.listen({ host: '127.0.0.1', port: 0 })
    const readerUrl = await reader.listen({ host: '127.0.0.1', port: 0 })
    return await run(writerUrl, readerUrl)
  } finally {
    await Promise.all([writer.close(), reader.close()])
    db.close()
    blank.close()
    local.close()
  }
}
