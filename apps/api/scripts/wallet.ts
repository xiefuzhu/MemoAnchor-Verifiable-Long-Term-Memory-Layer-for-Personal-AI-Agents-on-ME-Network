// Local ME testnet deployment console. Signing is restricted to the user's wallet.
import Fastify from 'fastify'
import { readFileSync } from 'node:fs'
import { z } from 'zod'
import { toEvm } from '../src/identity.ts'
import { env } from '../src/config.ts'
import { hash } from '../src/input.ts'
import { inspectDeployment, firstCommitment, verifyFirstWrite } from './registry-deployment.ts'
import { meGenesis, meTestnet, quote, saveEvidence, setLocalRegistry } from './me-testnet.ts'

if (env.ME_REGISTRY) throw Error('Registry already configured. Use npm run me:check to inspect it.')
if (!process.argv[2]) throw Error('Usage: npm run me:wallet -- ME_OR_EVM_ADDRESS')
const owner = toEvm(process.argv[2])
const { client, chainId } = await meTestnet()
const app = Fastify({ bodyLimit: 1024 })
const host = '127.0.0.1'
const port = 8790
const origin = 'http://' + host + ':' + port
app.addHook('onRequest', async (request, reply) => {
  if (request.headers.host !== host + ':' + port ||
      (request.method === 'POST' && request.headers.origin !== origin)) return reply.code(403).send()
  reply.header('Cache-Control', 'no-store')
  reply.header('Content-Security-Policy', "default-src 'self'; style-src 'self' 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'")
})
app.get('/', async (_, reply) => reply.type('text/html; charset=utf-8').send(readFileSync(new URL('./wallet.html', import.meta.url))))
app.get('/wallet.js', async (_, reply) => reply.type('text/javascript; charset=utf-8').send(readFileSync(new URL('./wallet.js', import.meta.url))))
app.get('/info', async () => ({ chainId, genesis: meGenesis, ...await quote(client, owner) }))

const hashes = z.object({ deploymentHash: hash, writeHash: hash.optional() }).strict()
app.post('/receipt', async (request, reply) => {
  const body = hashes.safeParse(request.body)
  if (!body.success) return reply.code(400).send({ message: 'Enter a 32-byte hexadecimal hash starting with 0x.' })
  const { deploymentHash, writeHash } = body.data
  const receipt = await client.waitForTransactionReceipt({
    hash: writeHash ?? deploymentHash, timeout: 45000, pollingInterval: 2500, checkReplacement: false
  })
  if (receipt.status !== 'success') throw Error('Transaction reverted. Check the wallet activity.')
  const { chain, registry, deploymentBlock } = await inspectDeployment(client, chainId, owner, deploymentHash)
  const commitment = firstCommitment(chainId, registry, owner, deploymentHash)
  const info = { registry, deploymentBlock, deploymentHash }
  const prefix = 'probe-' + chainId + '-' + registry
  if (writeHash) {
    const proof = await verifyFirstWrite(chain, deploymentHash, commitment, writeHash)
    const path = saveEvidence(prefix + '-verified', { ...proof, deploymentBlock })
    console.log('Verified on-chain deployment and first anchor:', path)
    return { ...info, proof, configSaved: setLocalRegistry(registry) }
  }
  const tx = await chain.preflight(commitment)
  saveEvidence(prefix + '-request', { chainId, deploymentHash, commitment, method: 'eth_sendTransaction', params: [tx] })
  console.log('Runtime verified. ME_REGISTRY=' + registry)
  return { ...info, request: tx, root: commitment.root }
})
app.setErrorHandler((error, _, reply) => {
  const e = error as Error & { shortMessage?: string }
  reply.code(409).send({ message: (e.shortMessage || e.message).slice(0, 256) })
})
await app.listen({ host, port })
console.log('MemoAnchor • ME testnet 400 • ' + owner + '\n' + origin)
