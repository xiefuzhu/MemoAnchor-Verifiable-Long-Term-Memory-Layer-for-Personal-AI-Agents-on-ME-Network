import assert from 'node:assert/strict'
import { BinaryReader } from 'cosmjs-types/binary'
import type { DaPublication } from '../../../packages/schema/index.ts'
import { matchBatch, namespace, sha256, shareCommitment } from './da.ts'

export const daRPC='https://beta-da-26657.explorer-testnet.me'
export const networkId='me-da'
const firstBlock='D39B8A3C61DBB48035CC3BBC5CDF7B233CF281F1920982B56913AD6C79150E41'
export const denom='udmec'

export async function getDA(path:string) {
  const res=await fetch(daRPC+path,{signal:AbortSignal.timeout(15000),redirect:'error'})
  if (!res.ok) throw Error('ME-DA HTTP '+res.status)
  const data=await res.json() as {result?:any;error?:{message:string}}
  if (!data.result) throw Error(data.error?.message??'Missing ME-DA response')
  return data.result
}

export async function checkNetwork() {
  const [status,first]=await Promise.all([getDA('/status'),getDA('/block?height=1')])
  assert.equal(status.node_info.network,networkId)
  assert.equal(first.block_id.hash,firstBlock)
  return Number(status.sync_info.latest_block_height)
}

export class PaymentRejected extends Error {}
export class UnmatchedBlock extends Error {}

// The transaction index contains the inner payment only. It locates a block,
// but cannot prove that the full blob was included.
export async function locatePayment(hash:string) {
  assert.match(hash,/^[0-9a-f]{64}$/i)
  const tx=await getDA('/tx?hash=0x'+hash)
  assert.equal(tx.hash.toUpperCase(),hash.toUpperCase())
  return Number(tx.height)
}

type Event={type:string;attributes:{key:string;value:string}[]}
type Result={code:number;log:string;events:Event[];gas_used:string}

async function readBlock(height:number) {
  assert(Number.isSafeInteger(height) && height>0)
  const [block,results]=await Promise.all([getDA('/block?height='+height),getDA('/block_results?height='+height)])
  assert.equal(block.block.header.chain_id,networkId)
  assert.equal(block.block.header.height,String(height))
  assert.equal(results.height,String(height))
  return {height,hash:String(block.block_id.hash),txs:(block.block.data.txs??[]) as string[],
    results:(results.txs_results??[]) as Result[]}
}

function checkEvent(events:Event[],signer:string,ns:Buffer,size:number) {
  const paid=events.find(e=>e.type==='celestia.blob.v1.EventPayForBlobs')
  assert.ok(paid,'Missing ME-DA payment event')
  const text=(s:string)=>Buffer.from(s,'base64').toString('utf8')
  const values=Object.fromEntries(paid.attributes.map(a=>[text(a.key),text(a.value)]))
  assert.deepEqual(JSON.parse(values.blob_sizes),[size])
  assert.deepEqual(JSON.parse(values.namespaces),[ns.toString('base64')])
  assert.equal(JSON.parse(values.signer),signer)
}

function matchPublication(block:Awaited<ReturnType<typeof readBlock>>,index:number,raw:Buffer,
    ns:Buffer,data:Uint8Array,signer?:string,hash?:string):DaPublication|null {
  const match=matchBatch(raw,data,signer,ns)
  if (!match || (hash && match.signedTxHash!==hash.toUpperCase())) return null
  const result=block.results[index]
  if (result.code!==0) throw new PaymentRejected('ME-DA payment failed at height '+block.height+': '+result.log)
  checkEvent(result.events,match.signer,ns,data.length)
  return {networkId,height:block.height,blockHash:block.hash,index,...match,
    gasUsed:result.gas_used,source:daRPC+'/block?height='+block.height}
}

// A project proof always starts from known, independently reconstructed Hub bytes.
export async function readPublication(height:number,signer:string|undefined,data:Uint8Array,hash?:string) {
  const block=await readBlock(height)
  for (const [index,encoded] of block.txs.entries()) {
    const result=matchPublication(block,index,Buffer.from(encoded,'base64'),namespace,data,signer,hash)
    if (result) return result
  }
  throw new UnmatchedBlock('This block contains no matching MemoAnchor blob and payment.')
}

// Public network diagnostics only. Never turn an unrelated publication into project evidence.
export async function inspectPayment(hash:string) {
  const height=await locatePayment(hash)
  const block=await readBlock(height)
  for(const [index,encoded] of block.txs.entries()) {
    const raw=Buffer.from(encoded,'base64')
    const outer=new BinaryReader(raw)
    if (outer.uint32()!==10) continue
    if (sha256(outer.bytes()).toString('hex')!==hash.toLowerCase()) continue
    if (outer.uint32()!==18) continue
    const blob=new BinaryReader(outer.bytes())
    if (blob.uint32()!==10) continue
    const ns=Buffer.concat([Buffer.alloc(1),blob.bytes()])
    if (blob.uint32()!==18) continue
    const bytes=blob.bytes()
    const publication=matchPublication(block,index,raw,ns,bytes,undefined,hash)
    if (publication) return {publication,namespace:ns.toString('base64'),size:bytes.length,
      commitment:shareCommitment(ns,bytes).toString('base64')}
  }
  throw new UnmatchedBlock('Expected one V0 blob for the requested payment.')
}
