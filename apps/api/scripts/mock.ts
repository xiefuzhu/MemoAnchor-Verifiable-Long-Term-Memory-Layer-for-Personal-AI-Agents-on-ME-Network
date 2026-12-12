import Fastify from 'fastify'
import data from '../../../fixtures/agent.json' with { type:'json' }
import type { Memory, Health } from '../../../packages/schema/index.ts'

export const api=Fastify()
const memory=data as Memory
const health:Health={mode:'mock',agentId:memory.agentId,demoOwner:memory.owner,
  chainId:0,registry:'0x0000000000000000000000000000000000000000',recall:'text'}
api.addHook('onRequest',async (_,reply)=>{reply.header('Access-Control-Allow-Origin','*')})
api.get('/health',async()=>health)
api.get('/memory',async req=>(req.query as {version?:string}).version==='1'
  ? {...memory,version:1,notes:memory.notes.slice(0,2)} : memory)
api.get('/recall',async()=>({mode:'text',hits:[{note:memory.notes[0],version:2,reason:'出行偏好'}]}))
api.get('/identity',async()=>({address:memory.owner,meAddress:'',status:'unavailable'}))
console.log('READ-ONLY MOCK, NO CHAIN',await api.listen({host:'127.0.0.1',port:Number(process.env.PORT||8787)}))
for(const signal of ['SIGINT','SIGTERM'] as const) process.once(signal,()=>void api.close())
