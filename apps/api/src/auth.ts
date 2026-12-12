import { stringToHex, verifyMessage } from 'viem'
import type { Hex, Login, LoginChallenge, Scope, Target } from '../../../packages/schema/index.ts'
import { Problem, conflict } from './errors.ts'
import { hashOf, nonce } from './hashing.ts'
import { toMe, type IdentityLookup } from './identity.ts'
import { keyOf } from './memory.ts'
import type { Store } from './store.ts'

type Ticket={key:string;expires:number}
type Challenge=Ticket & {message:string}
const iso=(time:number)=>new Date(time).toISOString()
const unauthorized=()=>new Problem(401,'AUTH_REQUIRED','Sign in with the wallet for this owner and agent.')

export function walletAuth(target:Target,store:Store,lookup:IdentityLookup) {
  const challenges=new Map<Hex,Challenge>()
  const sessions=new Map<string,Ticket>()

  function challenge(scope:Scope):LoginChallenge {
    const now=Date.now()
    for (const [id,c] of challenges) if (c.expires<=now) challenges.delete(id)
    const id=nonce()
    const expires=now+300_000
    const message=[
      'MemoAnchor personal agent login',scope.owner,'',
      'Allow this agent session to access local memory. No transaction or transfer.',
      'Agent: '+JSON.stringify(scope.agentId),'Chain ID: '+target.chainId,'Registry: '+target.registry,
      'Nonce: '+id,'Issued at: '+iso(now),'Expires: '+iso(expires)
    ].join('\n')
    challenges.set(id,{key:keyOf(scope),message,expires})
    return {...scope,...target,meAddress:toMe(scope.owner),nonce:id,message,expiresAt:iso(expires),
      request:{method:'personal_sign',params:[stringToHex(message),scope.owner]}}
  }

  async function login(scope:Scope,id:Hex,signature:Hex):Promise<Login> {
    const c=challenges.get(id)
    if (!c || c.key!==keyOf(scope) || c.expires<=Date.now()) throw unauthorized()
    challenges.delete(id)
    const ok=await verifyMessage({address:scope.owner,message:c.message,signature}).catch(()=>false)
    if (!ok) throw unauthorized()
    return issueSession(scope,'personal_sign')
  }

  async function issueSession(scope:Scope,authMethod:Login['authMethod']):Promise<Login> {
    const {identity,did}=await lookup(scope.owner)
    const binding=identity.status==='linked' && did ? hashOf('personal-me-id',[target,scope.owner,scope.agentId,did]) : undefined
    store.update(scope,state=>{
      const previous=state.versions.at(-1)?.binding??state.binding
      if (previous && previous!==binding) {
        if (identity.status==='unavailable') throw new Problem(503,'IDENTITY_UNAVAILABLE','Retry when the ME ID service is available.')
        conflict('BINDING_MISMATCH','This agent is already linked to another ME ID.')
      }
      if (binding && !state.binding) {
        state.binding=binding
        delete state.candidate
      }
    })
    const now=Date.now()
    for (const [token,s] of sessions) if (s.expires<=now) sessions.delete(token)
    const token=nonce()
    const expires=now+8*3_600_000
    sessions.set(token,{key:keyOf(scope),expires})
    return {owner:scope.owner,agentId:scope.agentId,token,expiresAt:iso(expires),identity,authMethod}
  }

  function authorize(scope:Scope,header?:string) {
    const ticket=header?.startsWith('Bearer ') ? sessions.get(header.slice(7)) : undefined
    if (!ticket || ticket.key!==keyOf(scope) || ticket.expires<=Date.now()) throw unauthorized()
  }
  return {challenge,login,authorize,issueSession}
}
