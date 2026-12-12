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

test('ME-DA single-share encoding agrees with the reference vector and binds the exact Hub evidence',async()=>{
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
})
