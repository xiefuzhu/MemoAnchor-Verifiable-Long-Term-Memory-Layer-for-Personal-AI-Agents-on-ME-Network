import type { Prepared, Scope } from '../../../packages/schema/index.ts'
import sample from '../../../fixtures/agent.json' with {type:'json'}
import { PersonalAgent } from '../src/agent.ts'
import { Store } from '../src/store.ts'
import { type Model } from '../src/recall.ts'
import { createServer } from '../src/server.ts'
import { startLocalChain } from './local-chain.ts'
import { passSandbox } from './pass-sandbox.ts'

export function magpie():Model {
  return {baseURL:'http://127.0.0.1:3425/v1',key:process.env.MAGPIE_API_KEY,
    name:'zhipu/glm-5.3-flash',fast:true,timeoutMs:60_000}
}

// Only the sample text is reused. IDs, roots, receipts and transactions are generated afresh.
export async function playground(idleMs:number,model?:Model,withPass=false) {
  const local=await startLocalChain()
  const store=new Store(':memory:')
  const agent=new PersonalAgent(store,local.chain)
  const scope:Scope={owner:local.owner,agentId:'personal'}
  async function sign(request:Prepared) {
    const {txHash}=await agent.sendLocal(scope,request.operationId,local.send)
    await agent.confirm(scope,request.operationId,txHash)
  }
  try {
    const [trip,project,privacy]=sample.notes.map(({title,body,tags})=>({title,body,tags}))
    const first=await agent.edit(scope,trip)
    const second=await agent.edit(scope,{...project,links:[first.notes[0].id]})
    await sign(await agent.snapshot(scope))
    const third=await agent.edit(scope,privacy)
    await agent.edit(scope,{...project,id:second.notes[1].id,links:[first.notes[0].id,third.notes[2].id]})
    await sign(await agent.snapshot(scope))
    const {action}=await agent.run(scope,'出行')
    await sign(await agent.anchor(scope,action.id))
    agent.model=model
    const sandbox=withPass?await passSandbox(local.owner):undefined
    const api=createServer(agent,{local,idleMs,mePass:sandbox?.config,lookup:sandbox?.lookup})
    sandbox?.attach(api)
    api.addHook('onClose',async()=>{store.close();local.close()})
    return api
  } catch (error) {
    store.close()
    local.close()
    throw error
  }
}
