import { createDecipheriv, createHmac } from 'node:crypto'
import type { Hex, Login, PassCallback, PassPoll, PassStart, Scope } from '../../../packages/schema/index.ts'
import { Problem } from './errors.ts'
import { nonce } from './hashing.ts'
import { toEvm } from './identity.ts'

// https://mepassportal-open.mec.me/en-US/docs/article_5
// The partner host is provisioned by ME. No browser or request selects it.
export type PassConfig={baseURL:string;appCode:string;secretKey:string}
export function passConfig(env:NodeJS.ProcessEnv):PassConfig|undefined {
  const {ME_PASS_AUTH_BASE_URL:baseURL,ME_PASS_APP_CODE:appCode,ME_PASS_SECRET_KEY:secretKey}=env
  if (!baseURL||!appCode||!secretKey) return
  const url=new URL(baseURL)
  if (url.protocol!=='https:'||url.search||url.hash||url.username||url.password)
    throw Error('ME_PASS_AUTH_BASE_URL must be the HTTPS authorization API base path.')
  return {baseURL:baseURL.replace(/\/+$/,''),appCode,secretKey}
}

type Attempt={
  scope:Scope;pollToken:Hex;expires:number
  status:'pending'|'cancelled'|'denied'|'approved'|'consumed'
  checking?:Promise<void>
}
const unavailable=()=>new Problem(503,'ME_PASS_UNAVAILABLE','Could not complete the ME Pass request. Retry later.')

export function passAuth(config:PassConfig|undefined,issueSession:(scope:Scope,method:'me_pass')=>Promise<Login>) {
  const attempts=new Map<string,Attempt>()
  function platform() {
    if (!config) throw new Problem(503,'ME_PASS_UNCONFIGURED','ME Pass is not configured on this server.')
    return config
  }
  async function request(path:string,body?:object) {
    const {baseURL}=platform()
    try {
      const r=await fetch(baseURL+path,{
        redirect:'error',signal:AbortSignal.timeout(8000),
        ...(body?{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify(body)}:{})
      })
      if (!r.ok) throw unavailable()
      const reply=await r.json() as {code:string;data:unknown}
      if (String(reply.code)!=='200') {
        if (!body && /^CUSTOMER200/.test(reply.code)) return null
        throw unavailable()
      }
      return reply.data
    } catch {throw unavailable()} // Never forward upstream bodies, URLs or access tokens.
  }

  async function start(scope:Scope):Promise<PassStart> {
    const {appCode,secretKey}=platform()
    const timestamp=Date.now()
    for (const [code,a] of attempts) if (a.expires<=timestamp) attempts.delete(code)
    const random=nonce().slice(2)
    const permission='user_info'
    const canonical='appCode='+appCode+'&nonce='+random+'&scope='+permission+'&timestamp='+timestamp
    const sign=createHmac('sha256',secretKey).update(canonical).digest('hex')
    const data=await request('/createMiniappAuthCode',{appCode,nonce:random,scope:permission,timestamp,sign}) as
      {authCode:string;expireTime:number;authCodeExpireSeconds:number}|null
    const authCode=data?.authCode
    const expires=Number(data?.expireTime??timestamp+Number(data?.authCodeExpireSeconds)*1000)
    if (!authCode || typeof authCode!=='string' || attempts.has(authCode) || !Number.isSafeInteger(expires)
        || expires<=Date.now() || expires>8.64e15) throw unavailable()
    const pollToken=nonce()
    attempts.set(authCode,{scope,pollToken,expires,status:'pending'})
    return {...scope,appCode,authCode,pollToken,expiresAt:new Date(expires).toISOString()}
  }

  // AES-256-ECB with PKCS padding is the partner's response format. Only the
  // application and account are used. Never retain profiles or upstream tokens.
  async function verifyAddress(entry:Attempt,accessToken:string) {
    const {appCode,secretKey}=platform()
    const encrypted=await request('/userAuthInfo?code='+encodeURIComponent(accessToken))
    let matches=false
    if (encrypted!==null) {
      if (typeof encrypted!=='string'||!/^([0-9a-f]{32})+$/i.test(encrypted)) throw unavailable()
      try {
        const key=Buffer.alloc(32)
        Buffer.from(secretKey,'utf8').copy(key,0,0,32)
        const decipher=createDecipheriv('aes-256-ecb',key,null)
        const profile=JSON.parse(Buffer.concat([decipher.update(Buffer.from(encrypted,'hex')),decipher.final()]).toString('utf8'))
        matches=profile.appCode===appCode && toEvm(profile.address)===entry.scope.owner
      } catch {throw unavailable()}
    }
    if (entry.status==='pending') entry.status=matches?'approved':'denied'
  }

  async function callback(data:PassCallback) {
    platform()
    const entry=attempts.get(data.code)
    // Acknowledge repeats without exchanging a token twice or issuing a session.
    if (!entry || entry.expires<=Date.now() || entry.status!=='pending') return {ok:true}
    if (data.cancelResult || data.result==='fail'||data.result==='false') entry.status='cancelled'
    else if (data.accessToken && (!data.result || data.result==='success'||data.result==='true')) {
      entry.checking??=verifyAddress(entry,data.accessToken).finally(()=>{delete entry.checking})
      await entry.checking
    }
    return {ok:true}
  }

  async function poll({authCode,pollToken}:Pick<PassStart,'authCode'|'pollToken'>):Promise<PassPoll> {
    platform()
    const entry=attempts.get(authCode)
    if (!entry || entry.expires<=Date.now()) return {status:'expired'}
    if (entry.pollToken!==pollToken || entry.status==='consumed')
      throw new Problem(401,'AUTH_REQUIRED','Use the original private poll token or restart login.')
    if (entry.status!=='approved') return {status:entry.status}
    entry.status='consumed'
    try {
      const login=await issueSession(entry.scope,'me_pass')
      return {status:'approved',login}
    } catch (error) {
      entry.status='approved'
      throw error
    }
  }
  return {start,callback,poll}
}
