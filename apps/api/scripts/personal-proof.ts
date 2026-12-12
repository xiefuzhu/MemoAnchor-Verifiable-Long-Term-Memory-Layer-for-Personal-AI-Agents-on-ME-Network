// Public synthetic evidence only. No wallet, signing code, private notes or model credentials.
import assert from 'node:assert/strict'
import { formatUnits, getAddress } from 'viem'
import evidence from '../../../contracts/evidence/me-personal.json' with { type:'json' }
import deployment from '../../../contracts/evidence/me-testnet-deployment.json' with { type:'json' }
import { PersonalAgent } from '../src/agent.ts'
import { Registry } from '../src/chain.ts'
import { env, listener } from '../src/config.ts'
import { Problem } from '../src/errors.ts'
import { hashOf } from '../src/hashing.ts'
import { resolveIdentity } from '../src/identity.ts'
import { check, portable, scope, snapshot } from '../src/input.ts'
import { verifyNote, verifyReceipt } from '../src/proofs.ts'
import { createServer } from '../src/server.ts'
import { Store } from '../src/store.ts'
import { checkHub } from './hub.ts'
import { meTestnet } from './me-testnet.ts'

assert.equal(evidence.chainId,deployment.chainId)
assert.equal(evidence.registry,deployment.registry)
const {client,chainId}=await meTestnet({
  rpc:env.ME_RPC_URL || 'http://118.175.0.249:8545',chainId:evidence.chainId
})
const chain=new Registry(client,{chainId,registry:getAddress(evidence.registry)})
await chain.check()
const sample=scope.parse(evidence.scope)
const versions=evidence.versions.map(v=>snapshot.parse(v))
const {input,output,receipt}=portable.parse({...sample,...evidence.call})
const hit=evidence.call.output.hits[0]
const disclosed=check.parse({...sample,version:hit.version,notes:[hit.note],proof:hit.proof})
const store=new Store(':memory:')
store.update(sample,state=>{state.versions=versions;state.actions=[receipt]})
const agent=new PersonalAgent(store,chain)

async function verify() {
  const history=await agent.memory(sample)
  assert.ok(history.head!==null && history.head>=3,'No complete on-chain history')
  assert.equal(history.snapshots.length,3)
  for(const item of history.snapshots) {
    assert.equal(item.status,item.version===history.head?'current':'historical')
    console.log('Snapshot',item.version,item.status,item.root)
  }
  const [initial,edited,restored]=versions
  assert.notDeepEqual(initial.notes,edited.notes)
  assert.equal(restored.restoredFrom,initial.version)
  assert.deepEqual(restored.notes,initial.notes)
  assert.equal(receipt.root,restored.root)
  assert.equal(receipt.version,restored.version)
  assert.equal(receipt.tool,'memory.prove')
  assert.equal(receipt.source,'agent')
  const proof=disclosed.proof!
  const note=disclosed.notes![0]
  assert.equal(proof.root,receipt.root)
  assert.equal(disclosed.version,receipt.version)
  const valid=await verifyNote(chain,sample,disclosed.version,note,proof)
  assert.equal(valid.status,history.snapshots[0].status)
  const changed=await verifyNote(chain,sample,disclosed.version,{...note,body:note.body+' '},proof)
  assert.equal(changed.status,'mismatch')
  const attestation=await verifyReceipt(chain,sample,receipt,{input,output})
  assert.equal(attestation.status,'verified')
  assert.equal((await verifyReceipt(chain,sample,receipt,{input,output:null})).status,'mismatch')
  console.log('Note membership',valid.status,'altered note',changed.status,'tool',attestation.status)

  // The old root is still valid history but cannot authorize another tool action.
  const stale={...sample,version:edited.version,root:edited.root,digest:receipt.digest,
    operationId:hashOf('personal-read-only-check',receipt.id)}
  await assert.rejects(chain.preflight(stale),e=>e instanceof Problem && e.code==='STALE_VERSION' && e.details.rootMatches===true)
  console.log('Historical root rejected by eth_call (no broadcast)')

  const hashes=[...versions.map(v=>v.txHash),receipt.txHash!]
  assert.equal(evidence.settlements.length,hashes.length)
  const rows=await Promise.all(hashes.map((hash,i)=>checkHub(client,hash,evidence.settlements[i].hubHash)))
  let total=0n
  for (const [i,{source,...row}] of rows.entries()) {
    const {source:original,...saved}=evidence.settlements[i]
    assert.deepEqual(row,saved)
    total+=BigInt(row.chargedUmec)-BigInt(row.refundedUmec)
    console.log('ME Hub',row.height,row.feeTestMEC,'test MEC',source)
  }
  assert.equal(formatUnits(total,8),evidence.feeTestMEC)
  console.log('Verified four existing transactions. Net fees:',evidence.feeTestMEC,'test MEC.')
}

if (process.argv.includes('--serve')) {
  const {host,port}=listener()
  const api=createServer(agent,{publicSample:sample,
    lookup:owner=>resolveIdentity(owner,env.ME_REST_URL||'https://beta-hub-1317.explorer-testnet.me')})
  api.addHook('onClose',async()=>store.close())
  for (const signal of ['SIGINT','SIGTERM'] as const) process.once(signal,()=>void api.close())
  const url=await api.listen({host,port})
  console.log('Read-only ME testnet sample',url+'/health')
  console.log(url+'/memory?'+new URLSearchParams(sample))
} else {
  try { await verify() } finally { store.close() }
}
