import assert from 'node:assert/strict'
import { BaseAccount } from 'cosmjs-types/cosmos/auth/v1beta1/auth'
import { QueryAccountRequest, QueryAccountResponse } from 'cosmjs-types/cosmos/auth/v1beta1/query'
import { QueryBalanceRequest, QueryBalanceResponse } from 'cosmjs-types/cosmos/bank/v1beta1/query'
import { PubKey } from 'cosmjs-types/cosmos/crypto/secp256k1/keys'
import { AuthInfo, SignDoc, TxBody, TxRaw } from 'cosmjs-types/cosmos/tx/v1beta1/tx'
import { SimulateRequest, SimulateResponse } from 'cosmjs-types/cosmos/tx/v1beta1/service'
import { SignMode } from 'cosmjs-types/cosmos/tx/signing/v1beta1/signing'
import { bytesToHex, hexToBytes, recoverPublicKey } from 'viem'
import { cosmosAddress, matchBatch, payForBlob, sha256, wrapBlob } from '../src/da.ts'

import { daRPC, denom, getDA, networkId, PaymentRejected } from '../src/da-reader.ts'
export { checkNetwork, daRPC, denom, networkId, PaymentRejected, readPublication, UnmatchedBlock } from '../src/da-reader.ts'

async function query(name:string,bytes:Uint8Array) {
  const path=encodeURIComponent(JSON.stringify('/cosmos.'+name))
  const {response}=await getDA('/abci_query?path='+path+'&data=0x'+Buffer.from(bytes).toString('hex'))
  if (name==='auth.v1beta1.Query/Account' && response.code===22 && response.log?.includes('NotFound')) return null
  if (response.code!==0) throw Error('ME-DA '+name+': '+response.log)
  return Buffer.from(response.value??'','base64')
}

export async function daAccount(address:string) {
  const [auth,bank]=await Promise.all([
    query('auth.v1beta1.Query/Account',QueryAccountRequest.encode({address}).finish()),
    query('bank.v1beta1.Query/Balance',QueryBalanceRequest.encode({address,denom}).finish())
  ])
  const coin=QueryBalanceResponse.decode(bank!).balance
  const balance=BigInt(coin?.amount??'0')
  if (!auth) return {address,balance,account:null}
  const any=QueryAccountResponse.decode(auth).account!
  assert.equal(any.typeUrl,'/cosmos.auth.v1beta1.BaseAccount')
  const account=BaseAccount.decode(any.value)
  assert.equal(account.address,address)
  return {address,balance,account}
}

// Sign mode DIRECT. The backend never needs a Cosmos private key.
export function signRequest(key:Uint8Array,account:BaseAccount,data:Uint8Array,gasLimit:bigint) {
  assert.equal(cosmosAddress(key),account.address)
  const msg=payForBlob(account.address,data)
  const bodyBytes=TxBody.encode(TxBody.fromPartial({messages:[msg]})).finish()
  const publicKey={typeUrl:'/cosmos.crypto.secp256k1.PubKey',value:PubKey.encode({key}).finish()}
  const signer={publicKey,modeInfo:{single:{mode:SignMode.SIGN_MODE_DIRECT}},sequence:account.sequence}
  const fee={gasLimit,amount:[{denom,amount:String((gasLimit+9n)/10n)}]}
  const authInfoBytes=AuthInfo.encode(AuthInfo.fromPartial({signerInfos:[signer],fee})).finish()
  const document=SignDoc.encode({bodyBytes,authInfoBytes,chainId:networkId,accountNumber:account.accountNumber}).finish()
  const transaction=(signature:Uint8Array)=>{
    assert.equal(signature.length,64)
    return TxRaw.encode({bodyBytes,authInfoBytes,signatures:[signature]}).finish()
  }
  return {document,fee,transaction}
}

export async function simulate(txBytes:Uint8Array) {
  const result=await query('tx.v1beta1.Service/Simulate',SimulateRequest.encode({txBytes}).finish())
  const gas=SimulateResponse.decode(result!).gasInfo?.gasUsed
  if (!gas) throw Error('Missing ME-DA gas estimate.')
  return gas
}

// Accept only a compact signature for this exact Cosmos SignDoc, never a wallet secret.
export async function signedBatch(request:ReturnType<typeof signRequest>,key:Uint8Array,data:Uint8Array,signature:Uint8Array) {
  assert.equal(signature.length,64)
  const hash=bytesToHex(sha256(request.document))
  const r=bytesToHex(signature.subarray(0,32)),s=bytesToHex(signature.subarray(32))
  const matches=await Promise.all([27n,28n].map(async v=>{
    const pub=await recoverPublicKey({hash,signature:{r,s,v}})
    const bytes=hexToBytes(pub)
    return Buffer.from([2+(bytes[64]&1),...bytes.slice(1,33)]).equals(key)
  }))
  assert.ok(matches.some(Boolean),'Signature does not match the DA payment request. Refresh the unsigned request.')
  const raw=wrapBlob(request.transaction(signature),data)
  const ids=matchBatch(raw,data,cosmosAddress(key))
  assert.ok(ids)
  return {raw,...ids}
}

export async function submitBatch(tx:Awaited<ReturnType<typeof signedBatch>>) {
  const res=await fetch(daRPC,{method:'POST',redirect:'error',signal:AbortSignal.timeout(20000),
    headers:{'content-type':'application/json'},body:JSON.stringify({
      jsonrpc:'2.0',id:1,method:'broadcast_tx_sync',params:{tx:tx.raw.toString('base64')}
    })})
  if (!res.ok) throw Error('ME-DA broadcast HTTP '+res.status)
  const body=await res.json() as {result?:{code:number;log:string;hash:string};error?:{message:string}}
  if (!body.result) throw Error(body.error?.message??'No ME-DA response')
  if (body.result.code!==0) throw new PaymentRejected('ME-DA CheckTx rejected the payment: '+body.result.log)
  const id=body.result.hash.toUpperCase()
  assert.ok(id===tx.signedTxHash || id===tx.blobTxHash,'Unexpected ME-DA transaction hash')
  return id
}
