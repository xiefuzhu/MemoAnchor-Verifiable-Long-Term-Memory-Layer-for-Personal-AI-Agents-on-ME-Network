// Local-only ME Pass partner simulator. Imported only by the disposable playground.
import { createCipheriv, createHmac, randomBytes } from 'node:crypto'
import Fastify, {type FastifyInstance} from 'fastify'
import { z } from 'zod'
import { zeroAddress, type Address } from 'viem'
import { Problem } from '../src/errors.ts'
import { toMe, type IdentityLookup } from '../src/identity.ts'

export async function passSandbox(owner:Address) {
  const fake=Fastify({logger:false})
  const appCode='memoanchor-sandbox'
  const secretKey=randomBytes(24).toString('hex')
  const path='/customer/openWeb/app/auth'
  const codes=new Map<string,number>()
  const authorizations=new Map<string,string>()
  const success=(data:unknown)=>({code:'200',message:'OK',timestamp:Date.now(),data})

  fake.post(path+'/createMiniappAuthCode',async req=>{
    const body=z.object({appCode:z.literal(appCode),nonce:z.string(),scope:z.literal('user_info'),
      timestamp:z.number(),sign:z.string()}).strict().parse(req.body)
    const source=['appCode','nonce','scope','timestamp'].map(k=>k+'='+body[k as keyof typeof body]).join('&')
    const expected=createHmac('sha256',secretKey).update(source).digest('hex')
    if (body.sign!==expected) return {code:'CUSTOMER30002'}
    const authCode=randomBytes(16).toString('hex')
    const expireTime=Date.now()+300_000
    for(const [code,expiry] of codes) if(expiry<=Date.now()) codes.delete(code)
    codes.set(authCode,expireTime)
    return success({authCode,expireTime,authCodeExpireSeconds:300})
  })
  fake.get(path+'/userAuthInfo',async req=>{
    const {code}=z.object({code:z.string()}).parse(req.query)
    const address=authorizations.get(code)
    if (!address) return {code:'CUSTOMER20020'}
    authorizations.delete(code)
    const cipher=createCipheriv('aes-256-ecb',Buffer.from(secretKey).subarray(0,32),null)
    const profile=JSON.stringify({appCode,address,meid:'demo-only',email:'sandbox@example.invalid'})
    return success(Buffer.concat([cipher.update(profile),cipher.final()]).toString('hex'))
  })
  const url=await fake.listen({host:'127.0.0.1',port:0})
  const lookup:IdentityLookup=async address=>{
    const account={address,meAddress:toMe(address)}
    return address===owner ? {identity:{...account,status:'linked',via:'main'},did:'sandbox-demo-id'} :
      {identity:{...account,status:'unlinked'}}
  }

  function attach(api:FastifyInstance) {
    api.post('/dev/me-pass',async req=>{
      const {authCode,decision}=z.object({authCode:z.string(),decision:z.enum(['approve','cancel','mismatch'])}).parse(req.body)
      if ((codes.get(authCode)??0)<=Date.now()) throw new Problem(404,'UNKNOWN_CODE','Start a fresh sandbox login.')
      const token=randomBytes(24).toString('base64')
      if (decision!=='cancel') authorizations.set(token,toMe(decision==='approve'?owner:zeroAddress))
      const query=decision==='cancel'?'result=fail&cancelResult=manualCancel':
        'accessToken='+encodeURIComponent(token)+'&result=success'
      try {
        const response=await api.inject({url:'/auth/me-pass/callback?'+query+'&&code='+authCode+'&used=true'})
        if (response.statusCode!==200) throw new Problem(502,'CALLBACK_FAILED','The sandbox callback was not accepted.')
        return {ok:true}
      } finally {authorizations.delete(token)}
    })
    api.addHook('onClose',async()=>fake.close())
  }

  return {lookup,attach,config:{appCode,secretKey,baseURL:url+path}}
}
