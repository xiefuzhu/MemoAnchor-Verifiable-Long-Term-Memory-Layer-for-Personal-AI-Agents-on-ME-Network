import { env } from '../src/config.ts'
import { launch } from '../src/launch.ts'
import { startLocalChain } from './local-chain.ts'

if (process.argv.includes('--magpie')) {
  // Only this explicit opt-in routes transcripts to the local Magpie gateway.
  Object.assign(env, { MODEL_BASE_URL:'http://127.0.0.1:3425/v1', MODEL_NAME:'zhipu/glm-5.3-flash',
    MODEL_API_KEY:env.MAGPIE_API_KEY ?? '', REVIEW_MODEL_NAME:'zhipu/glm-5.4', MODEL_FORMAT:'chat', MODEL_THINKING:'disabled' })
}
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
