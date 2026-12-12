import assert from 'node:assert/strict'
import {test} from 'node:test'
import {BaseAccount} from 'cosmjs-types/cosmos/auth/v1beta1/auth'
import {AuthInfo,SignDoc} from 'cosmjs-types/cosmos/tx/v1beta1/tx'
import {bytesToHex,hexToBytes,recoverAddress} from 'viem'
import {generatePrivateKey,privateKeyToAccount} from 'viem/accounts'
import evidence from '../../../contracts/evidence/me-personal.json' with {type:'json'}
import {cosmosAddress,encodeBatch,matchBatch,namespace,sha256,shareCommitment,wrapBlob} from '../src/da.ts'
import {scope,snapshot,receipt} from '../src/input.ts'
import {signRequest,signedBatch} from '../scripts/da-network.ts'
import {PaymentRejected,readPublication,UnmatchedBlock} from '../src/da-reader.ts'

test('ME-DA single-share encoding agrees with the reference vector and binds the exact Hub evidence',async t=>{
  // https://github.com/celestiaorg/celestia-openrpc/blob/v0.3.0/types/blob/blob_test.go
  const ns=Buffer.from('AAAAAAAAAAAAAAAAAAAAAAAAAAAAAQIDBAUGBwg=','base64')
  assert.equal(shareCommitment(ns,Buffer.from('hello world')).toString('base64'),
    'I6VBbcCIpcliy0hYTCLdX13m18ImVdABclJupNGueko=')
  const batch=encodeBatch({chainId:evidence.chainId,registry:scope.shape.owner.parse(evidence.registry)},
    scope.parse(evidence.scope),evidence.versions.map(v=>snapshot.parse(v)),receipt.parse(evidence.call.receipt))
  assert.equal(batch.length,349)
  assert.equal(shareCommitment(namespace,batch).toString('base64'),'Cc1fT1bmW1uXh1RwAWFA6SYTC5e0iSa4AuwC4xj/mmQ=')

  const wallet=privateKeyToAccount(generatePrivateKey())
  const pub=hexToBytes(wallet.publicKey)
  const key=Uint8Array.of(2+(pub[64]&1),...pub.slice(1,33))
  const address=cosmosAddress(key)
  const account=BaseAccount.fromPartial({address,accountNumber:2n,sequence:1n})
  const payment=signRequest(key,account,batch,100000n)
  const doc=SignDoc.decode(payment.document)
  assert.equal(doc.chainId,'me-da')
  assert.equal(AuthInfo.decode(doc.authInfoBytes).signerInfos[0].sequence,1n)
  const hash=bytesToHex(sha256(payment.document))
  const signature=await wallet.sign({hash})
  assert.equal(await recoverAddress({hash,signature}),wallet.address)
  const compact=hexToBytes(signature).slice(0,64)
  const signed=payment.transaction(compact)
  const {raw:tx}=await signedBatch(payment,key,batch,compact)
  const replay=signRequest(key,{...account,sequence:2n},batch,100000n)
  await assert.rejects(signedBatch(replay,key,batch,compact),/Signature does not match/)
  assert.ok(matchBatch(tx,batch,address))
  const changed=Buffer.from(batch)
  changed[changed.length-1]^=1
  assert.equal(matchBatch(tx,changed,address),null)
  assert.equal(matchBatch(wrapBlob(signed,changed),changed,address),null)

  // A synthetic block carrying the exact signed batch. Real network diagnostics
  // use --inspect and do not generate publication evidence for our workspace.
  const b64=(v:string)=>Buffer.from(v).toString('base64')
  const attributes=Object.entries({signer:address,blob_sizes:[batch.length],namespaces:[namespace.toString('base64')]})
    .map(([key,value])=>({key:b64(key),value:b64(JSON.stringify(value))}))
  const event={type:'celestia.blob.v1.EventPayForBlobs',attributes}
  const result={code:0,events:[event],gas_used:'42000'}
  const block={block_id:{hash:'test'},block:{header:{chain_id:'me-da',height:'7'},data:{txs:[tx.toString('base64')]}}}
  t.mock.method(globalThis,'fetch',async (url:string)=>Response.json({result:
    url.includes('/block_results?')?{height:'7',txs_results:[result]}:block}))
  const included=await readPublication(7,undefined,batch)
  assert.equal(included.signer,address)
  assert.equal(included.index,0)
  await assert.rejects(readPublication(7,address,changed),UnmatchedBlock)
  result.code=1
  await assert.rejects(readPublication(7,address,batch),PaymentRejected)
  result.code=0
  attributes[1].value=b64('[348]')
  await assert.rejects(readPublication(7,address,batch),assert.AssertionError)
})
