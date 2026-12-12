// Exercise the real login handlers in isolation. Never load a wallet secret,
// print an access token, open the user's database or submit a transaction.
import assert from 'node:assert/strict'
import { createInterface } from 'node:readline/promises'
import { generatePrivateKey, privateKeyToAccount } from 'viem/accounts'
import type { Identity, Login, LoginChallenge } from '../../../packages/schema/index.ts'
import deployment from '../../../contracts/evidence/me-testnet-deployment.json' with {type:'json'}
import { PersonalAgent } from '../src/agent.ts'
import { Registry } from '../src/chain.ts'
import { env } from '../src/config.ts'
import { resolveIdentity, toEvm, toMe } from '../src/identity.ts'
import { createServer } from '../src/server.ts'
import { Store } from '../src/store.ts'
import { meGenesis, meTestnet } from './me-testnet.ts'

const args=process.argv.slice(2)
const interactive=args.includes('--interactive')
const address=args.find(s=>!s.startsWith('--'))
if (interactive && !address) throw Error('Supply the wallet public me1… or 0x… address.')
const {client,chainId}=await meTestnet({rpc:env.ME_RPC_URL||'http://118.175.0.249:8545',chainId:deployment.chainId})
const chain=new Registry(client,{chainId,registry:toEvm(deployment.registry)},meGenesis)
await chain.check()
const db=new Store(':memory:')
const api=createServer(new PersonalAgent(db,chain),{
  lookup:owner=>resolveIdentity(owner,env.ME_REST_URL||'https://beta-hub-1317.explorer-testnet.me')
})

async function readSignature(c:LoginChallenge) {
  console.log('Confirm this exact UTF-8 message in your own wallet, with no transaction or transfer.')
  console.log(c.message)
  console.log('EIP-1193 request',JSON.stringify(c.request))
  const prompt=createInterface({input:process.stdin,output:process.stdout})
  try {
    const signature=(await prompt.question('Paste ONLY the resulting 0x signature here. Never enter a key or recovery phrase. ',
      {signal:AbortSignal.timeout(Math.max(1,Date.parse(c.expiresAt)-Date.now()))})).trim()
    if (!/^0x[0-9a-fA-F]{130}$/.test(signature)) throw Error('Expected a 65-byte personal_sign result.')
    return signature
  } finally {prompt.close()}
}

try {
  if (address) {
    const lookup=await api.inject({url:'/identity',query:{owner:address}})
    assert.equal(lookup.statusCode,200,'Invalid address.')
    const id=lookup.json<Identity>()
    console.log('Public ME ID lookup only',id.status,id.via??'',id.meAddress)
  }
  const temp=interactive?undefined:privateKeyToAccount(generatePrivateKey())
  const owner=temp?toMe(temp.address):address!
  const scope={owner,agentId:'personal'}
  const start=await api.inject({method:'POST',url:'/auth/challenge',payload:scope})
  assert.equal(start.statusCode,200)
  const c=start.json<LoginChallenge>()
  assert.equal(c.request.params[1],toEvm(owner))
  assert.equal(c.chainId,chainId)
  assert.equal(c.registry,chain.target.registry)
  const signature=temp?await temp.signMessage({message:{raw:c.request.params[0]}}):await readSignature(c)
  const verify=()=>api.inject({method:'POST',url:'/auth/verify',payload:{...scope,nonce:c.nonce,signature}})
  const response=await verify()
  if (response.statusCode!==200) throw Error('Wallet verification failed: '+response.json().code)
  const login=response.json<Login>()
  assert.equal(login.owner,c.owner)
  const query={owner:c.owner,agentId:c.agentId}
  const headers={authorization:'Bearer '+login.token}
  const read=await api.inject({url:'/memory',query,headers})
  assert.equal(read.statusCode,200)
  assert.equal((await verify()).statusCode,401)
  const bound=!!db.read(query).binding
  assert.equal(bound,login.identity.status==='linked')
  console.log(temp?'Temporary EVM signer (not a device test)':'External EVM signature accepted',
    {chainId,personalSign:true,workspaceRead:true,replayRejected:true,association:login.identity.status,bound})
} finally {await api.close();db.close()}
