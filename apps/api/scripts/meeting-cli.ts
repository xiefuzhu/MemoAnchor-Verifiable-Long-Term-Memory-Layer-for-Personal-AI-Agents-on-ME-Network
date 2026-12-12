import { join } from 'node:path'
import { env, registryAddress } from '../src/config.ts'
import { scope, hash } from '../src/input.ts'
import { toEvm } from '../src/identity.ts'
import { advance, exportMeeting } from './meeting.ts'
import { meTestnet } from './me-testnet.ts'

const [address, agentId, confirmation] = process.argv.slice(2)
if (!address || !agentId) throw Error('Usage: npm run me:meeting -- OWNER AGENT_ID [CONFIRMED_TX_HASH]')
const owner = toEvm(address)
const { chainId } = await meTestnet()
const base = 'http://127.0.0.1:' + (env.PORT || '8787')
const { state, dir } = await advance(base, scope.parse({ owner, agentId }),
  { chainId, registry: registryAddress() }, confirmation ? hash.parse(confirmation) : undefined)
if (state.pending) {
  const step = state.transactions.length + 1
  console.log('Confirmed transactions', state.transactions)
  console.log('Step', step, 'of 4.', state.pending.summary)
  if ('rules' in state.pending) console.log('Rules to save', state.pending.rules)
  else {
    console.log('Old preview refused', state.stale)
    console.log('Copy for the local partner inbox', state.preview3?.draft)
  }
  console.log('Review chain, account, fee and request before signing in the wallet.')
  console.log(join(dir, 'request-' + step + '.json'))
  console.log('Run this command again with the resulting EVM transaction hash as the last argument.')
} else {
  console.log('Confirmed three versions and one approval. Local sample evidence:', await exportMeeting(base, dir, state))
}
