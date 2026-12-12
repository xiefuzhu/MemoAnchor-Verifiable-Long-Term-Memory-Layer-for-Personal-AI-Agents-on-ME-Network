import {test} from 'node:test'
import { mkdtempDisposableSync } from 'node:fs'
import { join } from 'node:path'
import { tmpdir } from 'node:os'
import assert from 'node:assert/strict'
import { setTimeout as wait } from 'node:timers/promises'
import { generatePrivateKey, privateKeyToAccount } from 'viem/accounts'
import Fastify, { type FastifyInstance } from 'fastify'
import type { Hex, Prepared, Routes } from '../../../packages/schema/index.ts'
import { startLocalChain } from '../scripts/local-chain.ts'
import { playground } from '../scripts/playground.ts'
import { PersonalAgent } from '../src/agent.ts'
import { toMe } from '../src/identity.ts'
import { editNote, rebaseDraft } from '../src/memory.ts'
import { createServer } from '../src/server.ts'
import { Store } from '../src/store.ts'

function request(api:FastifyInstance) {
  return async <K extends keyof Routes>(route:K,data:Routes[K][0],status=200,token?:string):Promise<Routes[K][1]>=>{
    const [method,path]=route.split(' ')
    const query=new URLSearchParams(data as Record<string,string>)
    const res=await api.inject({
      method:method as 'GET'|'POST',url:method==='GET'?path+'?'+query:path,
      ...(method==='POST'?{payload:data}:{}),headers:token ? {authorization:'Bearer '+token} : {}
    })
    assert.equal(res.statusCode,status,route+' '+res.payload.slice(0,200))
    return res.json()
  }
}

test('personal memory: edit in flight, detect tampering, audit, recover on a clean device and roll forward',async t=>{
  const local=await startLocalChain()
  const db=new Store(':memory:')
  const second=new Store(':memory:')
  const api=createServer(new PersonalAgent(db,local.chain),{local,idleMs:30})
  const reader=createServer(new PersonalAgent(second,local.chain),{local})
  t.after(async()=>{await api.close();await reader.close();db.close();second.close();local.close()})
  const call=request(api),other=request(reader)
  const h=await call('GET /health',undefined)
  assert.equal(h.mode,'local')
  const s={owner:h.demoOwner!,agentId:h.agentId}
  const sign=async(prepared:Prepared)=>{
    const op={...s,operationId:prepared.operationId}
    const tx=await call('POST /dev/send',op)
    assert.deepEqual(await call('POST /dev/send',op),tx)
    assert.equal((await call('POST /confirm',{...op,...tx})).status,'confirmed')
    assert.deepEqual(await call('GET /operation',op),await call('POST /confirm',{...op,...tx}))
    return tx.txHash
  }
  const first=await call('POST /notes',{...s,note:{title:'出行',body:'高铁出发',tags:['交通']}})
  assert.equal(first.dirty,true)
  await wait(60)
  const candidate=(await call('GET /memory',s)).candidate
  const run=await call('POST /agent/run',{...s,q:'交通'})
  assert.equal(run.recall.hits[0].version,null)
  assert.equal(run.action.source,'agent')
  assert.equal(run.action.root,candidate?.root)
  await call('POST /actions/anchor',{...s,id:run.action.id},409)
  const v1=await call('POST /snapshots',s)
  assert.equal(v1.root,run.action.root)
  assert.deepEqual(await call('POST /snapshots',s),v1)
  await call('POST /notes',{...s,note:{title:'隐私',body:'不要公开住址',links:[first.notes[0].id]}})
  const tx1=await sign(v1)
  const edited=await call('GET /memory',s)
  assert.equal(edited.dirty,true)
  assert.equal(edited.notes.length,2)
  assert.equal(edited.snapshots[0].noteCount,1)
  await sign(await call('POST /actions/anchor',{...s,id:run.action.id}))
  const receipt=await call('GET /actions/receipt',{...s,id:run.action.id})
  assert.equal((await other('POST /receipts/verify',{...s,receipt,input:{q:'交通'},output:run.recall})).status,'verified')
  assert.equal((await other('POST /receipts/verify',{...s,receipt,input:{q:'other'}})).status,'mismatch')
  assert.equal((await other('POST /receipts/verify',{...s,receipt:{...receipt,source:'reported'}})).status,'mismatch')
  const v2=await call('POST /snapshots',s)
  await call('POST /confirm',{...s,operationId:v2.operationId,txHash:tx1},409)
  await sign(v2)
  const verifier=createServer(new PersonalAgent(second,local.chain))
  t.after(async()=>verifier.close())
  const verify=request(verifier)
  await verify('POST /verify',{...s,version:2},401)
  const disclosed=await call('POST /agent/run',{...s,q:'隐私',includeProof:true})
  assert.equal(disclosed.action.tool,'memory.prove')
  const {note,proof}=disclosed.recall.hits[0]
  assert.ok(proof)
  assert.ok(!JSON.stringify(proof).includes('高铁'))
  assert.equal((await verify('POST /verify',{...s,version:2,notes:[note],proof})).status,'current')
  const tampered=await verify('POST /verify',{...s,version:2,notes:[{...note,body:'changed'}],proof})
  assert.equal(tampered.status,'mismatch')
  assert.equal(tampered.changes,undefined)
  assert.equal((await verify('POST /verify',{...s,version:1,notes:[note],proof})).status,'mismatch')
  assert.equal((await verify('POST /receipts/verify',{...s,receipt})).status,'verified')
  const historical=await call('GET /memory',{...s,version:1})
  assert.equal(historical.snapshots[1].status,'historical')
  const copy=structuredClone(edited.notes)
  copy[1].links=[]
  const altered=await call('POST /verify',{...s,version:2,notes:copy})
  assert.equal(altered.status,'mismatch')
  assert.deepEqual(altered.changes?.map(c=>[c.id,c.fields]),[[copy[1].id,['links']]])
  copy[0].body+=' '
  assert.equal((await call('POST /verify',{...s,version:1,notes:[copy[0]]})).status,'mismatch')
  assert.equal((await call('POST /verify',{...s,version:2})).status,'current')
  const action=await call('POST /actions',{...s,tool:'privacy.redact',summary:'隐藏住址',input:'private-text',output:null})
  assert.equal(action.source,'reported')
  assert.ok(!JSON.stringify(db.read(s)).includes('private-text'))
  await sign(await call('POST /actions/anchor',{...s,id:action.id}))
  assert.equal((await call('POST /actions/verify',{...s,id:action.id})).status,'verified')
  const password='test-only-transfer'
  const backup=await call('POST /backup',{...s,password})
  assert.ok(!JSON.stringify(backup).includes('住址'))
  await other('POST /import',{...s,backup,password:'wrong'},422)
  const imported=await other('POST /import',{...s,backup,password})
  assert.equal(imported.actions[0].status,'verified')
  assert.deepEqual(imported.notes,edited.notes)
  assert.ok((await other('GET /notes/export',s)).pages[1].markdown.includes(first.notes[0].id))
  await other('POST /notes',{...s,note:{title:'住宿',body:'无烟房'}})
  const restored=await call('POST /rollback',{...s,version:1})
  assert.equal(restored.head,2)
  assert.deepEqual(restored.notes,historical.notes)
  const diff=await call('GET /memory/diff',s)
  assert.equal(diff.from.status,'current')
  assert.equal(diff.to.status,'draft')
  assert.equal(diff.to.restoredFrom,1)
  assert.deepEqual(diff.changes.map(c=>[c.kind,c.id]),[['removed',note.id]])
  await sign(await call('POST /snapshots',s))
  assert.equal((await call('GET /memory',s)).snapshots[0].restoredFrom,1)
  assert.equal((await verify('POST /verify',{...s,version:2,notes:[note],proof})).status,'historical')
  await other('POST /import',{...s,password,backup},409)
  await other('POST /agent/run',{...s,q:'交通'},409)
  assert.equal((await call('GET /recall',{...s,q:'隐私',version:2})).hits.length,1)
  const recent=await call('POST /backup',{...s,password})
  const disconnected=second.read(s)
  const signed=db.read(s).versions
  // The other device rolled back to v1, removing the target of a new v2 link.
  editNote(disconnected,{...disconnected.work!.notes[2],links:[edited.notes[1].id]})
  assert.throws(()=>rebaseDraft(s,structuredClone(disconnected),signed),{code:'UNSAVED_CHANGES'})
  for (const choice of ['local','backup'] as const) {
    const copy=structuredClone(disconnected)
    rebaseDraft(s,copy,signed,choice)
    const notes=copy.work!.notes
    assert.equal(notes.some(n=>n.id===edited.notes[1].id),choice==='local')
    assert.equal(notes.find(n=>n.title==='住宿')!.links.length,choice==='local'?1:0)
  }
  const merged=await other('POST /import',{...s,password,backup:recent})
  assert.equal(merged.version,3)
  assert.equal(merged.dirty,true)
  assert.deepEqual(merged.notes.map(n=>n.title),['出行','住宿'])
  const edit={title:'出行',id:first.notes[0].id}
  await other('POST /notes',{...s,note:{...edit,body:'公交'}})
  await call('POST /notes',{...s,note:{...edit,body:'地铁'}})
  await sign(await call('POST /snapshots',s))
  const latest=await call('POST /backup',{...s,password})
  await other('POST /import',{...s,password,backup:latest},409)
  assert.equal((await other('GET /memory',s)).notes[0].body,'公交')
  const resolved=await other('POST /import',{...s,password,backup:latest,onConflict:'backup'})
  assert.deepEqual(resolved.notes.map(n=>n.body),['地铁','无烟房'])
  db.update(s,state=>{state.versions[3].notes[0].body='corrupted'})
  assert.equal((await call('GET /memory',s)).snapshots[0].status,'mismatch')
  await call('POST /agent/run',{...s,q:'交通'},409)
})

test('remember keeps quoted facts, protects manual notes and discards stale model results',async t=>{
  const local=await startLocalChain()
  const db=new Store(':memory:')
  const agent=new PersonalAgent(db,local.chain)
  const api=createServer(agent,{local})
  const model=Fastify()
  t.after(async()=>{await api.close();await model.close();db.close();local.close()})
  const call=request(api)
  const s={owner:local.owner,agentId:'learn'}
  const text='我偏好静音座位。今天只是试乘。'
  await call('POST /agent/remember',{...s,text},409)
  const manual=await call('POST /notes',{...s,note:{title:'出行',body:'private detail'}})
  const expected={title:'座位偏好',quote:'我偏好静音座位',target:null}
  let plan:object[]=[expected]
  let beforeReply=async()=>{}
  let payload=''
  model.post('/chat/completions',async req=>{
    payload=JSON.stringify(req.body)
    await beforeReply()
    return {choices:[{message:{content:JSON.stringify({edits:plan})}}]}
  })
  const baseURL=await model.listen({host:'127.0.0.1',port:0})
  agent.model={name:'local',baseURL,key:undefined,fast:true,timeoutMs:5000}
  const saved=await call('POST /agent/remember',{...s,text})
  assert.ok(!payload.includes('private detail'))
  assert.ok(!JSON.stringify(db.read(s)).includes('试乘'))
  assert.equal(saved.changes[0].after?.origin,'agent')
  assert.equal(saved.action?.root,saved.candidate?.root)
  assert.equal((await call('POST /agent/remember',{...s,text})).outcome,'unchanged')
  const change={...expected,quote:'以后我偏好靠窗',target:saved.changes[0].id}
  const update={...s,text:change.quote+'。我也偏好前排。'}
  plan=[change,{...expected,quote:'我也偏好前排',target:manual.notes[0].id}]
  await call('POST /agent/remember',update,502)
  plan=[{...change,quote:'不存在的原文'}]
  await call('POST /agent/remember',update,502)
  assert.equal(db.read(s).candidate?.root,saved.candidate?.root)
  plan=[change]
  beforeReply=async()=>{
    await call('POST /notes',{...s,note:{id:change.target,title:'座位偏好',body:'我已手工选择'}})
  }
  await call('POST /agent/remember',update,409)
  const state=await call('GET /memory',s)
  assert.equal(state.notes[1].origin,undefined)
  assert.equal(state.notes[1].body,'我已手工选择')
  assert.equal(state.actions.length,1)
})

test('wallet login binds address, agent and ME association without exposing a DID or a signer',async t=>{
  const local=await startLocalChain()
  const db=new Store(':memory:')
  const wallet=privateKeyToAccount(generatePrivateKey())
  const s={owner:wallet.address,agentId:'personal'}
  let did='synthetic-id'
  const api=createServer(new PersonalAgent(db,local.chain),{
    lookup:async address=>({identity:{address,meAddress:toMe(address),status:'linked',via:'sub'},did})
  })
  t.after(async()=>{await api.close();db.close();local.close()})
  const call=request(api)
  await call('GET /memory',s,401)
  await call('POST /dev/send',{...s,operationId:('0x'+'1'.repeat(64)) as Hex},404)
  const displayed={owner:toMe(s.owner),agentId:s.agentId}
  await call('POST /auth/me-pass/start',displayed,503)
  await call('POST /dev/me-pass',{authCode:'demo',decision:'approve'},404)
  const challenge=await call('POST /auth/challenge',displayed)
  assert.equal(challenge.owner,s.owner)
  assert.equal(challenge.meAddress,displayed.owner)
  assert.equal(challenge.request.method,'personal_sign')
  const [raw,owner]=challenge.request.params
  assert.equal(owner,s.owner)
  assert.equal(Buffer.from(raw.slice(2),'hex').toString('utf8'),challenge.message)
  const proof={...displayed,nonce:challenge.nonce,signature:await wallet.signMessage({message:{raw}})}
  const login=await call('POST /auth/verify',proof)
  assert.equal(login.identity.via,'sub')
  assert.ok(!JSON.stringify(login).includes(did))
  await call('POST /auth/verify',proof,401)
  await call('GET /memory',{...s,agentId:'other'},401,login.token)
  await call('POST /notes',{...s,note:{title:'test',body:'sample'}},200,login.token)
  await call('POST /snapshots',s,200,login.token)
  assert.equal(db.read(s).binding,db.read(s).candidate?.binding)
  did='changed'
  const next=await call('POST /auth/challenge',s)
  await call('POST /auth/verify',{...s,nonce:next.nonce,signature:await wallet.signMessage({message:next.message})},409)
})

test('ME Pass sandbox requires an encrypted account match and one private poll token',async t=>{
  const api=await playground(30_000,undefined,true)
  t.after(async()=>api.close())
  const call=request(api)
  const health=await call('GET /health',undefined)
  assert.equal(health.mePass,'sandbox')
  const scope={owner:health.demoOwner!,agentId:health.agentId}
  await call('GET /memory',scope,401)
  for (const decision of ['cancel','mismatch','approve'] as const) {
    const start=await call('POST /auth/me-pass/start',{...scope,owner:toMe(scope.owner)})
    assert.equal(start.owner,scope.owner)
    const {authCode,pollToken}=start
    const ticket={authCode,pollToken}
    const poll=()=>call('POST /auth/me-pass/poll',ticket)
    assert.equal((await poll()).status,'pending')
    await call('GET /auth/me-pass/callback',{code:authCode,used:'true'})
    assert.equal((await poll()).status,'pending')
    await call('POST /dev/me-pass',{authCode,decision})
    // Callback retries must not overwrite previous results or grant another session.
    await call('GET /auth/me-pass/callback',{code:authCode,result:'success',accessToken:'retry'})
    await call('POST /auth/me-pass/poll',{authCode,pollToken:('0x'+'0'.repeat(64)) as Hex},401)
    const result=await poll()
    if (decision!=='approve') {
      assert.deepEqual(result,{status:decision==='cancel'?'cancelled':'denied'})
      continue
    }
    assert.equal(result.status,'approved')
    assert.equal(result.login.authMethod,'me_pass')
    assert.equal(result.login.identity.via,'main')
    assert.doesNotMatch(JSON.stringify(result),/demo-only|sandbox@example|sandbox-demo-id|accessToken|secretKey/)
    await call('GET /memory',scope,200,result.login.token)
    await call('GET /memory',{...scope,agentId:'other'},401,result.login.token)
    await call('POST /auth/me-pass/poll',ticket,401)
  }
})

test('SQLite preserves an in-flight operation on restart and offline edits never acquire a verified status',async t=>{
  const local=await startLocalChain()
  const tmp=mkdtempDisposableSync(join(tmpdir(),'memoanchor-personal-'))
  const path=join(tmp.path,'test.sqlite')
  let db=new Store(path)
  let api=createServer(new PersonalAgent(db,local.chain),{local})
  t.after(async()=>{await api.close();db.close();tmp.remove();local.close()})
  const s={owner:local.owner,agentId:'device'}
  const first=request(api)
  await first('POST /notes',{...s,note:{title:'偏好',body:'喜欢夜班火车'}})
  const {operationId}=await first('POST /snapshots',s)
  const {txHash}=await first('POST /dev/send',{...s,operationId})
  await api.close()
  db.close()
  db=new Store(path)
  api=createServer(new PersonalAgent(db,local.chain),{local})
  const resumed=request(api)
  assert.deepEqual(await resumed('GET /operation',{...s,operationId}),{operationId,txHash,status:'pending'})
  await resumed('POST /confirm',{...s,operationId,txHash})
  const offline=t.mock.method(local.chain,'check',async()=>{throw Error('offline')})
  const draft=await resumed('POST /notes',{...s,note:{title:'住宿',body:'需要无烟房'}})
  assert.equal(draft.head,null)
  assert.equal(draft.snapshots[0].status,'unavailable')
  assert.equal(draft.notes.length,2)
  await resumed('POST /snapshots',s,503)
  offline.mock.restore()
  assert.equal((await resumed('POST /snapshots',s)).version,2)
})
