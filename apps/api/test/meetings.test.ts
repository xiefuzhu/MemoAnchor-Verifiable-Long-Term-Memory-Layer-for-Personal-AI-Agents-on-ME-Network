import { test } from 'node:test'
import assert from 'node:assert/strict'
import { setTimeout as pause } from 'node:timers/promises'
import { zeroAddress, zeroHash } from 'viem'
import type { Candidate, Extraction, Meeting, Rule } from '../../../packages/schema/index.ts'
import { createServer } from '../src/server.ts'
import { Agent } from '../src/agent.ts'
import { Store } from '../src/store.ts'
import { startLocalChain } from '../scripts/local-chain.ts'
import { hashOf } from '../src/hashing.ts'
import { buildPreview, buildVersion } from '../src/memory.ts'
import { completeSources } from '../src/sources.ts'
import { extractMeeting, referencesMatch } from '../src/extract.ts'
import { disclosureFor, renameFor } from '../src/disclosure.ts'

const scope = { owner: zeroAddress, agentId: 'planning' }
const lines = [
  ['Wei','把“青瓦”改称“晴天”。'], ['Wei','把“白云”改称“蓝天”。'],
  ['Lin','谁来把青 瓦送到青瓦路 12 号？'], ['Mo','我接。'],
  ['Lin','交期是什么时候？'], ['Mo','周五前。跟踪号 ZX-591 仅限内部。'],
  ['Mo','秘密洽谈地点为中庭。'], ['Wei','明天联合演示青瓦和白云。']
].map(([speaker,text],i) => ({ speaker, text, id: 'u'+i, ...(i===6 ? {private:true} : {}) }))
const meeting: Meeting = { meetingId:'board', title:'Launch', lines }
const names: Candidate[] = [
  {id:'publicName',from:'青瓦',to:'晴天',lineId:'u0',audiences:['partners']},
  {id:'publicName',from:'白云',to:'蓝天',lineId:'u1',audiences:['partners']}
]
function sample() {
  const data = { meeting, engine:'model' as const, candidates:names,
    restrictions:[{lineId:'u5',text:'跟踪号 ZX-591 仅限内部。',terms:['ZX-591']}],
    preserve:[{lineId:'u2',text:'青瓦路'}], actions:[
    { lineId:'u3',sourceLineIds:['u5','u2','u3','u2'],text:'把青瓦送到青瓦路 12 号',owner:'Mo',due:'周五前' }
  ], decisions:[{lineId:'u6',text:'改在中庭洽谈。'},{lineId:'u7',text:'联合演示青瓦和白云。'}] }
  completeSources(data,meeting)
  return { ...data, extractionId:hashOf('extraction',data) } as Extraction
}
test('name mappings, source turns and private fragments survive independent memory changes', () => {
  const e=sample()
  assert(referencesMatch(e,meeting))
  assert.deepEqual(e.actions[0].sourceLineIds,['u2','u3','u5'])
  assert(!referencesMatch({...e,actions:[{...e.actions[0],sourceLineIds:['nonexistent']}]},meeting))
  const change={kind:'save' as const,adopt:['publicName' as const],remove:[],extractionId:e.extractionId}
  const first={...buildVersion({...scope,parent:0,change},[],e),txHash:zeroHash}
  const req={...scope,extractionId:e.extractionId,version:1,audience:'partners'}
  const {preview}=buildPreview(req,first,e)
  assert.equal(first.rules.length,2)
  assert.match(preview.internal.body,/中庭/)
  assert.match(JSON.stringify(preview.internal),/ZX-591/)
  assert.match(preview.draft.body,/晴天和蓝天/)
  assert.match(preview.draft.body,/晴天送到青瓦路 12 号/)
  assert.doesNotMatch(JSON.stringify(preview.draft),/中庭|ZX-591|青 瓦|白云/)
  assert.deepEqual(preview.draft.citations.map(c=>c.lineId),['u2','u3','u5','u7'])
  assert.equal(preview.draft.citations[2].quote,'周五前。')
  assert.match(preview.draft.citations[0].quote,/晴天送到青瓦路/)
  assert.match(buildPreview({...req,audience:'staff'},first,e).preview.draft.body,/青瓦和白云/)
  const edited=buildPreview({...req,edit:{body:'青瓦 zx-591',citationIds:['u5','u6']}},first,e)
  assert.doesNotMatch(JSON.stringify(edited.pending.publication),/zx-591|中庭/i)
  assert.deepEqual(edited.preview.disclosure?.missingCitationIds,['u2','u3','u6','u7'])
  const second={...buildVersion({...scope,parent:1,change:{...change,adopt:[],remove:['publicName'],nameFrom:'白云'}},[first],e),txHash:zeroHash}
  assert.equal(second.rules.length,1)
  const third=buildVersion({...scope,parent:2,change:{kind:'restore',ruleId:'publicName',nameFrom:'白云',sourceVersion:1}},[first,second],null)
  assert.deepEqual(third.rules,first.rules)
})
test('only source-backed restrictions suppress a repeated amount in quotes and edits', () => {
  const e = sample()
  e.meeting = { ...meeting, lines: [
    { id:'a', speaker:'A', text:'上季度交易流水为 76.5 万元。仍需核对退款。' },
    { id:'b', speaker:'B', text:'活动预算为 12 万元。' }
  ] }
  const draft = {body:'核对 76.5万元，活动预算 12 万元。',citations:[{ lineId:'a', quote:'' }]}
  assert.match(disclosureFor(e).apply(draft).body,/76\.5/)
  e.restrictions = [{lineId:'a',text:'上季度交易流水为 76.5 万元。',terms:['76.5 万元']}]
  const safe = disclosureFor(e).apply(draft)
  assert.doesNotMatch(JSON.stringify(safe),/76\.5/)
  assert.match(safe.citations[0].quote,/仍需核对退款/)
  assert.match(safe.body,/12 万元/)
})
test('releasing a proposed mask is an author decision and never overrides a private line', () => {
  const e=sample()
  const change={kind:'save' as const,adopt:['publicName' as const],remove:[],extractionId:e.extractionId}
  const saved={...buildVersion({...scope,parent:0,change},[],e),txHash:zeroHash}
  const req={...scope,extractionId:e.extractionId,version:1,audience:'partners'}
  e.review={...scope,model:'reviewer',version:1,audience:'partners',root:saved.root,proposalId:e.extractionId,
    status:'needs_review',issues:[],relaxed:[{lineId:'u2',text:'青瓦路',terms:['青瓦路']}]}
  assert(buildPreview(req,saved,e).pending.needsDecision)
  const retain=buildPreview({...req,reviewDecision:'keep_private'},saved,e)
  assert.doesNotMatch(JSON.stringify(retain.preview.draft),/青瓦路|中庭/)
  const allow=buildPreview({...req,reviewDecision:'accept'},saved,e)
  assert.match(allow.preview.draft.body,/青瓦路/)
  assert.doesNotMatch(JSON.stringify(allow.pending.publication),/中庭|proposalId|relaxed|reviewDecision/)
})
test('aliases are literal and simultaneous, respecting words, addresses and longer products', () => {
  const rename=renameFor([['Oak','Pine'],['Pine','Ash'],['Oak+','Pear']].map(([from,to]) =>
    ({id:'publicName',lineId:'u0',meetingId:'m',source:lines[0],from,to} as Rule)), ['Oak Street'])
  assert.equal(rename('Oak, OAK+, Pine, Oakwood, 13 Oak Street.'),'Pine, Pear, Ash, Oakwood, 13 Oak Street.')
})
test('the same job can be reattached and retried after an upstream timeout without double inference', async t => {
  const local=await startLocalChain()
  const store=new Store(':memory:')
  const model={name:'controlled',baseURL:'http://127.0.0.1:1/v1',timeoutMs:30}
  const app=createServer({agent:new Agent(store,local.chain),local,model})
  t.after(async()=>{await app.close();store.close();local.close()})
  let requests=0
  t.mock.method(globalThis,'fetch', async (_url:string,init:RequestInit) => {
    requests++
    if(requests<=2) {
      await pause(200,undefined,{signal:init.signal!})
    }
    const content=JSON.stringify({decisions:[],actions:[]})
    return Response.json({choices:[{message:{content}}]})
  })
  const payload={meeting,engine:'model'}
  const sync=await app.inject({method:'POST',url:'/extract',payload})
  assert.equal(sync.statusCode,504)
  assert.equal(sync.json().code,'MODEL_TIMEOUT')
  const submit=()=>app.inject({method:'POST',url:'/extract/jobs',payload})
  const job=await submit()
  const {jobId}=job.json()
  assert.equal(job.statusCode,202)
  assert.equal((await submit()).json().jobId,jobId)
  async function result() {
    for(let i=0;i<60;i++) {
      const res=await app.inject('/extract/jobs?jobId='+jobId)
      if(res.json().status!=='running')return res.json()
      await pause(5)
    }
    assert.fail('job never settled')
  }
  assert.equal((await result()).error.code,'MODEL_TIMEOUT')
  await app.inject({method:'POST',url:'/extract/jobs/retry',payload:{jobId}})
  const success=await result()
  assert.equal(success.status,'succeeded')
  assert.deepEqual(store.extraction(success.extractionId).meeting,meeting)
  assert.deepEqual(store.extraction(success.extractionId).candidates,[])
  assert.equal((await submit()).json().extractionId,success.extractionId)
  assert.equal(requests,3)
})

test('malformed quotes get one JSON-mode retry and an unsupported alias stays out of memory', async t => {
  const calls: RequestInit[] = []
  t.mock.method(globalThis, 'fetch', async (_url: string, options: RequestInit) => {
    calls.push(options)
    const content = calls.length === 1 ? '{"text":"please say "yes""}' : JSON.stringify({
      candidates: [{ id: 'publicName', from: 'Oak', to: 'Pine', lineId: 'u2' }],
      decisions: [], actions: [{ lineId: 'u3', text: '交付样品', owner: 'Mo', due: '周五前',
        sourceLineIds: ['u2','u3','u5'] },
        { lineId: 'u7', text: '参加联合演示', owner: ['Mo','Wei'], due: '明天' }]
    })
    return Response.json({ choices: [{ message: { content } }] })
  })
  const e = await extractMeeting({ meeting, engine: 'model' }, { baseURL: 'http://127.0.0.1:1/v1', name: 'controlled' })
  assert.equal(calls.length, 2)
  assert.equal(calls[0].signal, calls[1].signal)
  assert.equal(JSON.parse(String(calls[1].body)).response_format.type, 'json_object')
  assert.equal(e.candidates.length, 0)
  assert.equal(e.candidateIssues?.[0].code, 'NAME_NOT_IN_SOURCE')
  assert.equal(e.actions[0].lineId, 'u3')
  assert.equal(e.actions[1].owner, 'Mo & Wei')
  assert.deepEqual(e.actions[0].sourceLineIds, ['u2','u3','u5'])
})
