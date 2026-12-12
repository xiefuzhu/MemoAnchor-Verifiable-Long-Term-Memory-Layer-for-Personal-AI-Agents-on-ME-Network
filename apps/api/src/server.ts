import Fastify from 'fastify'
import { BaseError } from 'viem'
import { z } from 'zod'
import type { Health, Hex, Scope, Tx } from '../../../packages/schema/index.ts'
import type { PersonalAgent } from './agent.ts'
import { walletAuth } from './auth.ts'
import { envelope } from './backup.ts'
import { Problem } from './errors.ts'
import { resolveIdentity, toEvm, type IdentityLookup } from './identity.ts'
import * as input from './input.ts'
import { keyOf } from './memory.ts'
import { passAuth, type PassConfig } from './me-pass.ts'
import { verifyNote, verifyReceipt } from './proofs.ts'

type Options={
  local?:{owner:Hex;send:(tx:Tx)=>Promise<Hex>}
  publicSample?:Scope
  mePass?:PassConfig
  lookup?:IdentityLookup; idleMs?:number
}

export function createServer(agent:PersonalAgent,options:Options={}) {
  const {local,publicSample,lookup=owner=>resolveIdentity(owner),idleMs=30_000}=options
  const {chain,store}=agent
  const app=Fastify({logger:false,bodyLimit:32*1024*1024})
  const auth=walletAuth(chain.target,store,lookup)
  const pass=passAuth(options.mePass,auth.issueSession)
  const timers=new Map<string,NodeJS.Timeout>()

  // A burst of edits produces a single unsigned candidate. Never ask a background task to sign.
  function schedule(scope:Scope) {
    const key=keyOf(scope)
    clearTimeout(timers.get(key))
    const timer=setTimeout(()=>{
      timers.delete(key)
      try {
        agent.consolidate(scope)
      } catch {
        app.log.error('Could not save the idle snapshot.')
      }
    },idleMs)
    timers.set(key,timer.unref())
  }
  for (const scope of store.drafts()) schedule(scope)
  app.addHook('onClose',async()=>{for (const timer of timers.values()) clearTimeout(timer)})
  app.addHook('onRequest',async(req,res)=>{
    res.header('cache-control','no-store')
    if (publicSample && req.method!=='GET' && !['/verify','/actions/verify','/receipts/verify'].includes(req.routeOptions.url??''))
      throw new Problem(405,'READ_ONLY','Public testnet sample. Use the local sandbox to edit notes.')
  })
  app.setErrorHandler((err,req,res)=>{
    if (err instanceof Problem) return res.code(err.status).send({code:err.code,message:err.message})
    if (err instanceof z.ZodError) return res.code(400).send({code:'INVALID_INPUT',message:'Check '+(err.issues[0]?.path.join('.')||'the request')+'.'})
    if (err instanceof BaseError) return res.code(503).send({code:'CHAIN_UNAVAILABLE',message:'Cannot reach the configured registry.'})
    if (err instanceof Error && 'statusCode' in err && typeof err.statusCode==='number' && err.statusCode<500)
      return res.code(err.statusCode).send({code:'INVALID_REQUEST',message:'Check the JSON request and its size.'})
    req.log.error('Unhandled request failure')
    return res.code(500).send({code:'SERVER_ERROR',message:'The agent could not complete this request.'})
  })
  app.setNotFoundHandler((_req,res)=>res.code(404).send({code:'NOT_FOUND',message:'Unknown route.'}))

  app.get('/health',async():Promise<Health>=>({
    mode:local?'local':'me',mePass:!options.mePass?'off':local?'sandbox':'configured',...chain.target,agentId:'personal',recall:agent.model?'model':'text',
    ...(local?{demoOwner:local.owner}:{}),
    ...(publicSample?{demoOwner:publicSample.owner,agentId:publicSample.agentId,readOnly:true}:{})
  }))
  app.get('/identity',async req=>{
    const {owner}=z.object({owner:z.string()}).parse(req.query)
    let address:Hex
    try {address=toEvm(owner)} catch {throw new Problem(400,'INVALID_OWNER','Expected an EVM or ME address.')}
    return (await lookup(address)).identity
  })
  app.post('/auth/me-pass/start',async req=>pass.start(input.walletScope.parse(req.body)))
  app.get('/auth/me-pass/callback',async req=>pass.callback(input.passCallback.parse(req.query)))
  app.post('/auth/me-pass/poll',async req=>pass.poll(input.passPoll.parse(req.body)))
  app.post('/auth/challenge',async req=>auth.challenge(input.walletScope.parse(req.body)))
  app.post('/auth/verify',async req=>{
    const data=input.signIn.parse(req.body)
    return auth.login(data,data.nonce,data.signature)
  })

  function authorize(scope:Scope,header?:string) {
    if (publicSample) {
      if (keyOf(scope)!==keyOf(publicSample)) throw new Problem(403,'SAMPLE_ONLY','Select the public demo workspace.')
      return
    }
    if (options.mePass || scope.owner!==local?.owner) auth.authorize(scope,header)
  }
  function route<T extends Scope>(method:'GET'|'POST',url:string,schema:z.ZodType<T>,run:(scope:Scope,data:T)=>unknown) {
    app.route({method,url,handler:async req=>{
      const data=schema.parse(method==='GET'?req.query:req.body)
      const scope={owner:data.owner,agentId:data.agentId}
      authorize(scope,req.headers.authorization)
      return run(scope,data)
    }})
  }
  route('GET','/memory',input.history,(s,d)=>agent.memory(s,d.version))
  route('GET','/memory/diff',input.diff,(s,d)=>agent.diff(s,d.from,d.to))
  route('GET','/recall',input.recall,(s,d)=>agent.recall(s,d.q,d.version,d.includeProof))
  route('GET','/notes/export',input.scope,s=>agent.exportNotes(s))
  route('POST','/agent/remember',input.remember,async(s,d)=>{
    const result=await agent.remember(s,d.text)
    if (result.outcome==='saved') schedule(s)
    return result
  })
  route('POST','/agent/run',input.run,(s,d)=>agent.run(s,d.q,d.includeProof))
  route('POST','/notes',input.edit,async(s,d)=>{
    const memory=await agent.edit(s,d.note)
    schedule(s)
    return memory
  })
  route('POST','/rollback',input.restore,async(s,d)=>{
    const memory=await agent.rollback(s,d.version)
    schedule(s)
    return memory
  })
  route('POST','/snapshots',input.scope,s=>agent.snapshot(s))
  app.post('/verify',async req=>{
    const data=input.check.parse(req.body)
    if (data.proof) return verifyNote(chain,data,data.version,data.notes![0],data.proof)
    authorize(data,req.headers.authorization)
    return agent.verify(data,data.version,data.notes)
  })
  route('POST','/actions',input.report,(s,d)=>agent.report(s,d))
  route('POST','/actions/anchor',input.actionRef,(s,d)=>agent.anchor(s,d.id))
  route('POST','/actions/verify',input.actionRef,(s,d)=>verifyReceipt(chain,s,agent.receipt(s,d.id)))
  route('GET','/actions/da',input.daEvidence,(s,d)=>agent.da(s,d.id,d.height))
  route('GET','/actions/receipt',input.actionRef,(s,d)=>agent.receipt(s,d.id))
  app.post('/receipts/verify',async req=>{
    const data=input.portable.parse(req.body)
    return verifyReceipt(chain,data,data.receipt,data)
  })
  route('POST','/backup',input.scope.extend({password:input.password}),(s,d)=>agent.backup(s,d.password))
  route('POST','/import',input.scope.extend({
    password:input.password,backup:envelope,onConflict:z.enum(['local','backup']).optional()
  }),async(s,d)=>{
    const memory=await agent.import(s,d.password,d.backup,d.onConflict)
    if (memory.dirty) schedule(s)
    return memory
  })
  route('GET','/operation',input.operation,(s,d)=>agent.operation(s,d.operationId))
  if (local) route('POST','/dev/send',input.operation,(s,d)=>{
    if (s.owner!==local.owner) throw new Problem(403,'DEMO_ONLY','Use the local demo owner.')
    return agent.sendLocal(s,d.operationId,local.send)
  })
  route('POST','/confirm',input.confirm,(s,d)=>agent.confirm(s,d.operationId,d.txHash))
  return app
}
