import { launch } from '../src/launch.ts'
import { startLocalChain } from './local-chain.ts'

const local = await startLocalChain()
try {
  const app = await launch(local.chain, local)
  console.log('Disposable browser demo account:', local.owner)
  for (const signal of ['SIGINT', 'SIGTERM'] as const) process.once(signal, async () => {
    await app.close()
    local.close()
  })
} catch (err) {
  local.close()
  throw err
}
