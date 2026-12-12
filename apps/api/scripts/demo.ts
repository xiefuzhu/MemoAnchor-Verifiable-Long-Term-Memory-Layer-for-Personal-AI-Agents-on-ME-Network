// Synthetic notes only. Exercise the HTTP handlers against an isolated Anvil deployment.
import assert from 'node:assert/strict'
import type { Action, Confirmation, Health, Prepared, Recall, ToolReceipt, Verification } from '../../../packages/schema/index.ts'
import { magpie, playground } from './playground.ts'

const model=process.argv.includes('--magpie') ? magpie() : undefined
const api=await playground(30_000,model)
try {
  const url=await api.listen({host:'127.0.0.1',port:0})
  const health=await (await fetch(url+'/health')).json() as Health
  const scope={owner:health.demoOwner!,agentId:health.agentId}
  async function post<T>(path:string,payload:object):Promise<T> {
    const res=await fetch(url+path,{method:'POST',headers:{'content-type':'application/json'},
      body:JSON.stringify({...scope,...payload})})
    if (!res.ok) throw Error(path+' '+res.status+' '+(await res.json() as {code:string}).code)
    return await res.json() as T
  }
  const input={q:model?'要把行程转给外部合作方，应该先隐去哪些私人信息？':'隐私',includeProof:true}
  const {recall,action}=await post<{recall:Recall;action:Action}>('/agent/run',input)
  assert.equal(recall.mode,model?'model':'text')
  const hit=recall.hits[0]
  assert.ok(hit?.proof,'Expected a note with a membership proof')
  console.log('Local EVM',health.chainId,model?.name??'text',hit.note.title,hit.reason)
  const check=(body:string)=>post<Verification>('/verify',{version:hit.version,notes:[{...hit.note,body}],proof:hit.proof})
  const proof=await check(hit.note.body)
  const changed=await check(hit.note.body+' ')
  assert.equal(proof.status,'current')
  assert.equal(changed.status,'mismatch')
  const {operationId}=await post<Prepared>('/actions/anchor',{id:action.id})
  const tx=await post<{txHash:string}>('/dev/send',{operationId})
  const confirmed=await post<Confirmation>('/confirm',{operationId,...tx})
  assert.equal(confirmed.status,'confirmed')
  const params=new URLSearchParams({...scope,id:action.id})
  const receipt=await (await fetch(url+'/actions/receipt?'+params)).json() as ToolReceipt
  const verified=await post<Action>('/receipts/verify',{receipt,input,output:recall})
  assert.equal(verified.status,'verified')
  console.log({version:proof.version,root:proof.root,original:proof.status,edited:changed.status,
    tool:verified.tool,source:verified.source,receipt:verified.status,localTx:verified.txHash})
} finally {await api.close()}
