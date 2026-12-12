import assert from 'node:assert/strict'
import { test } from 'node:test'
import { meetingClient } from '../../../packages/meeting-client/index.ts'
import type { Hex } from '../../../packages/schema/index.ts'
import { startLocalChain } from '../scripts/local-chain.ts'
import { connect } from '../scripts/scenario.ts'
import { Agent } from '../src/agent.ts'
import { createServer } from '../src/server.ts'
import { Store } from '../src/store.ts'

test('one paste, resumable review, selective notes, non-blocking conflicts and reversible edits across a signature', async t => {
  const local = await startLocalChain()
  const db = new Store(':memory:')
  const gateway = 'http://127.0.0.1:1/v1'
  const app = createServer({ agent: new Agent(db, local.chain), local,
    model: { baseURL:gateway, name:'writer', reviewer:{baseURL:gateway, name:'reader'} } })
  t.after(async () => { await app.close(); db.close(); local.close() })
  const base = await app.listen({ host:'127.0.0.1', port:0 })
  const client = await meetingClient({ base })
  const other = await meetingClient({ base, agentId:'other' })
  const call = connect(base)
  const { scope } = client
  await client.save({ title:'Unrelated', body:'DO NOT OPEN', state:'reference' })
  const real = globalThis.fetch
  const calls: string[] = []
  let id: string | undefined
  t.mock.method(globalThis, 'fetch', async (url:string, init:RequestInit) => {
    if (!String(url).startsWith(gateway)) return real(url,init)
    const { model, messages } = JSON.parse(String(init.body))
    const input = JSON.parse(messages.at(-1).content)
    calls.push(model)
    assert(!JSON.stringify(input).includes('DO NOT OPEN'))
    const question = input.meeting.title === 'Question'
    const proposed = { decisions:[], readNoteIds:id ? [id] : [], actions:question ? [] :
      [{ text:'Send the report', lineId:'L1', owner:'Ana', due:'Friday' }] }
    const reviewed = {
      issues: calls.length === 2 || question ? [{kind:'question',lineIds:[question ? 'L1' : 'invalid'],reason:'Which date?'}] : [],
      noteSuggestions:[{ id, title:'Report', body:'Send to operations', state:'open', lineIds:['L1'],
        owner:null, due:question ? 'Monday' : null }]
    }
    if (id && model === 'reader') assert.equal(input.openedNotes[0].id,id)
    else assert(!input.openedNotes)
    return Response.json({ choices:[{ message:{ content:JSON.stringify(model === 'writer' ? proposed : reviewed) } }] })
  })
  const text = 'Ana: I will send the report to operations by Friday.'
  let jobId!: Hex
  await assert.rejects(client.meet(text, { onProgress:job => { jobId = job.jobId } }), { code:'INVALID_REVIEW' })
  const job = await client.retry(jobId)
  assert.equal(job.result.meeting.lines[0].speaker,'Ana')
  const [saved] = job.notes.saved
  id = saved.id
  assert.equal(saved.owner,'Ana')
  assert.equal(saved.due,'Friday')
  assert.equal(saved.version,null)
  assert.equal((await client.meet(text)).jobId,jobId)
  assert.equal((await client.resume(jobId)).jobId,jobId)
  assert.deepEqual(calls,['writer','reader','reader'])
  assert.equal((await other.notes()).entries.length,0)

  const conflict = await client.meet('Lee：Maybe Monday for the report?', {title:'Question'})
  assert.equal(conflict.notes.pending.length,1)
  assert.equal(conflict.notes.saved.length,0)
  assert.equal(conflict.notes.reminders[0].due,'Friday')
  const draft = await client.prepareAnchor()
  const ref = { ...scope, operationId:draft.operationId }
  const edit = await client.save({ id, state:'done', title:'Report', body:'Delivered' })
  const tx = await call('POST /dev/send',ref)
  assert.equal((await call('POST /confirm',{...ref,...tx})).status,'anchored')
  assert.equal((await client.notes()).localEdits,1)
  assert.equal((await client.notes()).reminders.length,0)
  await assert.rejects(client.undo(saved), { code:'NOTE_CHANGED' })
  const restored = await client.undo(edit.note)
  assert.deepEqual(restored.history.map(h => h.note.version),[1,null,null])
  assert.equal(restored.history.at(-1)?.sources[0].id,'L1')
  assert.equal(restored.note.due,'Friday')
  assert.equal((await client.notes()).reminders.length,1)
})
