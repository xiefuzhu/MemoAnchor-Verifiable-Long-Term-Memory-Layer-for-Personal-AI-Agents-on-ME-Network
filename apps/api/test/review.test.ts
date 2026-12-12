import { test } from 'node:test'
import assert from 'node:assert/strict'
import { setTimeout as wait } from 'node:timers/promises'
import { startLocalChain } from '../scripts/local-chain.ts'
import { Agent } from '../src/agent.ts'
import { Store } from '../src/store.ts'
import { createServer } from '../src/server.ts'

test('review is independent, retriable, scoped to an exact draft and cannot approve its own questions', async t => {
  const local=await startLocalChain()
  const db=new Store(':memory:')
  const gateway='http://127.0.0.1:1/v1'
  const agent=new Agent(db,local.chain)
  const app=createServer({agent,local,model:{baseURL:gateway,name:'writer',reviewer:{baseURL:gateway,name:'reader'}}})
  t.after(async()=>{await app.close(); db.close(); local.close()})
  const scope={owner:local.owner,agentId:'pilot'}
  const meeting={meetingId:'m',title:'Pickup',lines:[
    {id:'a',speaker:'Li',text:'Who will pick up Oak at Oak Park?'},
    {id:'b',speaker:'Jo',text:'I will.'},
    {id:'c',speaker:'Li',text:'Always call Oak Pine for customers.'},
    {id:'d',speaker:'Mo',text:'Should we withhold the date?'}
  ]}
  const proposal={decisions:[],actions:[{lineId:'b',owner:'Jo',due:null,text:'Pick up Oak at Oak Park'}],
    candidates:[{id:'publicName',from:'Oak',to:'Pine',lineId:'c'}]}
  const realFetch=globalThis.fetch
  const calls:string[]=[]
  t.mock.method(globalThis,'fetch',async (url:string,init:RequestInit)=>{
    if(!String(url).startsWith(gateway)) return realFetch(url,init)
    const {model,messages}=JSON.parse(String(init.body))
    const input=JSON.parse(messages.at(-1).content)
    calls.push(model)
    if(model==='reader'){
      assert.equal(messages.length,2)
      assert.deepEqual(input.meeting,meeting)
      assert(!JSON.stringify(input).includes(scope.owner))
      if(input.activeMemory.rules.length) assert.equal(input.activeMemory.rules[0].to,'Pine')
    }
    const answer=model==='writer'?proposal:{
      publicCitationIds:input.authorEdit ? ['a','b'] : ['a'],
      issues:[{kind:'question',lineIds:['d'],reason:'Confirm whether to withhold dates.'}],
      changes:{actions:[{...proposal.actions[0],sourceLineIds:calls.length===2?['bad']:['a','b']}],
        preserve:[{lineId:'a',text:'Oak Park'}]}
    }
    return Response.json({choices:[{message:{content:JSON.stringify(answer)}}]})
  })
  const post=async(url:string,payload:object)=>(await app.inject({method:'POST',url,payload})).json()
  async function finish(id:string) {
    for(let i=0;i<50;i++) {
      const job=(await app.inject('/review/jobs?jobId='+id)).json()
      if(job.status!=='running')return job
      await wait(5)
    }
    assert.fail('review never completed')
  }
  const raw=await post('/extract',{meeting,engine:'model'})
  const first={...scope,extractionId:raw.extractionId,version:0,audience:'customers'}
  const {jobId}=await post('/review/jobs',first)
  assert.equal((await finish(jobId)).error.code,'INVALID_REVIEW')
  await post('/review/jobs/retry',{jobId})
  const done=await finish(jobId)
  const choice={kind:'save',adopt:['publicName'],remove:[],extractionId:done.extractionId}
  const save=(c:object)=>post('/versions',{...scope,parent:0,change:c})
  assert.equal((await save({...choice,extractionId:raw.extractionId})).code,'REVIEW_REQUIRED')
  assert.equal((await save(choice)).code,'REVIEW_DECISION')
  const op=await save({...choice,acceptReview:true})
  const ref={...scope,operationId:op.operationId}
  const tx=await post('/dev/send',ref)
  assert.equal((await post('/confirm',{...ref,txHash:tx.txHash})).status,'anchored')
  assert.equal((await post('/review/jobs',first)).code,'STALE_VERSION')
  const req={...first,version:1}
  const next=await finish((await post('/review/jobs',req)).jobId)
  assert.notEqual(next.extractionId,done.extractionId)
  assert.equal((await post('/review/jobs',req)).extractionId,next.extractionId)
  const approvedInput={...req,extractionId:next.extractionId}
  const preview=await post('/preview',approvedInput)
  assert(!!preview.needsDecision)
  assert.equal(preview.review.proposalId,raw.extractionId)
  assert.match(preview.draft.body,/Pine at Oak Park/)
  assert.deepEqual(preview.internal.citations.map((c:{lineId:string})=>c.lineId),['a','b'])
  assert.deepEqual(preview.draft.citations.map((c:{lineId:string})=>c.lineId),['a'])
  assert.deepEqual(preview.disclosure.missingCitationIds,['b'])
  assert.equal((await post('/approve',{...scope,operationId:preview.operationId})).code,'REVIEW_DECISION')
  assert.equal((await post('/preview',{...approvedInput,edit:{body:'Changed'}})).code,'REVIEW_OUTDATED')
  assert.equal((await post('/preview',{...approvedInput,audience:'press'})).code,'REVIEW_OUTDATED')
  const ok=await post('/preview',{...approvedInput,reviewDecision:'accept'})
  assert((await post('/approve',{...scope,operationId:ok.operationId})).tx)
  // 'a' was added in review. The edited copy is rechecked against the original proposal.
  const edit={exceptNameFrom:'Oak',citationIds:['a']}
  const exception=await finish((await post('/review/jobs',{...req,edit})).jobId)
  const temp={...req,extractionId:exception.extractionId,edit}
  assert((await post('/preview',temp)).needsDecision)
  const oneOff=await post('/preview',{...temp,reviewDecision:'accept'})
  assert.match(oneOff.draft.body,/Oak at Oak Park/)
  assert.deepEqual(oneOff.draft.citations,[{lineId:'a',quote:meeting.lines[0].text}])
  assert.equal((await post('/preview',{...temp,edit:{}})).code,'REVIEW_OUTDATED')
  assert.match((await post('/preview',approvedInput)).draft.body,/Pine at Oak Park/)
  assert.deepEqual(calls,['writer','reader','reader','reader','reader'])
  assert(!db.extraction(raw.extractionId).review)
})
