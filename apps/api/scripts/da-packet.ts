import assert from 'node:assert/strict'
import { hexToBytes, keccak256, recoverPublicKey, serializeTransaction } from 'viem'
import { publicKeyToAddress } from 'viem/accounts'
import evidence from '../../../contracts/evidence/me-personal.json' with { type:'json' }
import deployment from '../../../contracts/evidence/me-testnet-deployment.json' with { type:'json' }
import { Registry } from '../src/chain.ts'
import { env } from '../src/config.ts'
import { cosmosAddress, encodeBatch, namespace, sha256, shareCommitment } from '../src/da.ts'
import { portable, scope, snapshot } from '../src/input.ts'
import { verifyReceipt, verifyVersion } from '../src/proofs.ts'
import { checkNetwork, daAccount, denom, networkId, signRequest, simulate } from './da-network.ts'
import { meTestnet } from './me-testnet.ts'

export async function personalPacket() {
  assert.equal(evidence.registry,deployment.registry)
  assert.equal(evidence.chainId,deployment.chainId)
  const {client,chainId}=await meTestnet({
    rpc:env.ME_RPC_URL||'http://118.175.0.249:8545',chainId:evidence.chainId
  })
  const sample=scope.parse(evidence.scope)
  const chain=new Registry(client,{chainId,registry:scope.shape.owner.parse(evidence.registry)})
  const versions=evidence.versions.map(v=>snapshot.parse(v))
  const {input,output,receipt}=portable.parse({...sample,...evidence.call})
  assert.ok(receipt.txHash)
  const [height,head,tx,attestation]=await Promise.all([
    checkNetwork(),chain.head(sample),client.getTransaction({hash:receipt.txHash}),
    verifyReceipt(chain,sample,receipt,{input,output})
  ])
  assert.equal(attestation.status,'verified')
  const checked=await Promise.all(versions.map(v=>verifyVersion(chain,sample,v,head)))
  for(const proof of checked) assert.ok(proof.status==='current'||proof.status==='historical')
  // Derive the DA signer from this sample's public EVM signature. Never reinterpret
  // the Hub address as a Cosmos public-key hash.
  assert.equal(tx.type,'legacy')
  const signingBytes=serializeTransaction({type:'legacy',chainId,nonce:tx.nonce,
    gas:tx.gas,gasPrice:tx.gasPrice,to:tx.to!,data:tx.input,value:tx.value})
  const pub=await recoverPublicKey({hash:keccak256(signingBytes),signature:{r:tx.r,s:tx.s,v:tx.v}})
  assert.equal(publicKeyToAddress(pub),sample.owner)
  const raw=hexToBytes(pub)
  const key=Uint8Array.of(2+(raw[64]&1),...raw.slice(1,33))
  const signer=cosmosAddress(key)
  const data=encodeBatch(chain.target,sample,versions,receipt)
  const packet={networkId,signer,namespace:namespace.toString('base64'),shareVersion:0,
    size:data.length,commitment:shareCommitment(namespace,data).toString('base64'),
    sha256:sha256(data).toString('hex'),data:data.toString('base64')}
  return {packet,height,key,data}
}

export async function preparePayment(batch:Awaited<ReturnType<typeof personalPacket>>) {
  const {account,balance}=await daAccount(batch.packet.signer)
  if (!account || !balance) return {balance,request:null}
  const limit=200_000n
  const draft=signRequest(batch.key,account,batch.data,limit)
  const used=await simulate(draft.transaction(new Uint8Array(64)))
  const gas=(used*125n/100n+999n)/1000n*1000n
  if (gas>limit) throw Error('DA gas estimate exceeds the sample limit.')
  const request=signRequest(batch.key,account,batch.data,gas)
  if (balance<BigInt(request.fee.amount[0].amount)) throw Error('Insufficient '+denom+' for this batch.')
  return {balance,request}
}
