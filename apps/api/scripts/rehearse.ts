import { Agent } from '../src/agent.ts'
import { Registry, clientFor } from '../src/chain.ts'
import { createServer } from '../src/server.ts'
import { Store } from '../src/store.ts'
import { env } from '../src/config.ts'
import { startLocalChain, type LocalChain } from './local-chain.ts'

export async function rehearse<T>(run: (writer: string, reader: string, local: LocalChain) => Promise<T>, keepOpen = false) {
  const local = await startLocalChain()
  const db = new Store(':memory:')
  const blank = new Store(':memory:')
  const independent = new Registry(clientFor(local.rpc), local.chain.target)
  const writer = createServer({ agent: new Agent(db, local.chain), local, webOrigin: env.WEB_ORIGIN,
    model: env.MODEL_BASE_URL && env.MODEL_NAME ?
      { baseURL: env.MODEL_BASE_URL, name: env.MODEL_NAME, key: env.MODEL_API_KEY, llama: env.MODEL_FORMAT === 'llama' } : undefined })
  const reader = createServer({ agent: new Agent(blank, independent), local, readOnly: true, webOrigin: env.WEB_ORIGIN })
  try {
    const port = Number(env.PORT || 8787)
    const writerUrl = await writer.listen({ host: '127.0.0.1', port: keepOpen ? port : 0 })
    const readerUrl = await reader.listen({ host: '127.0.0.1', port: keepOpen ? port + 1 : 0 })
    const result = await run(writerUrl, readerUrl, local)
    if (keepOpen) {
      console.log('Publisher', writerUrl, 'Independent reader', readerUrl)
      console.log('Agent: release-partners  Owner:', local.owner)
      console.log('Press Ctrl+C to stop the demonstration.')
      await new Promise<void>(resolve => {
        const stop = () => {
          process.off('SIGINT', stop)
          process.off('SIGTERM', stop)
          resolve()
        }
        process.once('SIGINT', stop)
        process.once('SIGTERM', stop)
      })
    }
    return result
  } finally {
    await Promise.all([writer.close(), reader.close()])
    db.close()
    blank.close()
    local.close()
  }
}
