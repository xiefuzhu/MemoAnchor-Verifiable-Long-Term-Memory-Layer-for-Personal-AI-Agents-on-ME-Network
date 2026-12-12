// Public example. A spend requires both an explicit flag and an externally signed, current SignDoc.
import assert from 'node:assert/strict'
import {existsSync,readFileSync} from 'node:fs'
import {join} from 'node:path'
import {setTimeout as pause} from 'node:timers/promises'
import {hexToBytes,type Hex} from 'viem'
import {dataDir} from '../src/config.ts'
import {inspectPayment,locatePayment} from '../src/da-reader.ts'
import {preparePayment,personalPacket} from './da-packet.ts'
import {checkNetwork,denom,PaymentRejected,readPublication,signedBatch,submitBatch,UnmatchedBlock} from './da-network.ts'
import {saveEvidence} from './me-testnet.ts'

const command=process.argv[2]
if (command==='--inspect') {
  await checkNetwork()
  const sample=await inspectPayment(process.argv[3])
  console.log('Public ME-DA reader diagnostic only. No MemoAnchor publication claimed.',sample)
} else await publication()

async function publication() {
  const batch=await personalPacket()
  const {packet,height}=batch
  const pendingPath=join(dataDir,'personal-da-submission.json')
  const saved=()=>existsSync(pendingPath)?JSON.parse(readFileSync(pendingPath,'utf8')):null
  const read=(n:number)=>readPublication(n,packet.signer,batch.data)
  function verified(publication:Awaited<ReturnType<typeof read>>) {
    console.log('Publication verified',publication)
    console.log(saveEvidence('personal-da-verified',{packet,publication}))
  }

  async function follow() {
    const pending=saved()
    if (!pending || pending.rejected) throw Error('No pending DA submission to resume.')
    assert.equal(pending.commitment,packet.commitment)
    const until=Date.now()+120_000
    // For an interrupted run the index may save thousands of sequential RPCs.
    // If indexing is delayed or unavailable, keep the saved cursor.
    let cursor=await locatePayment(pending.signedTxHash).catch(()=>pending.fromHeight)
    while (Date.now()<until) {
      const tip=await checkNetwork()
      while (cursor<=tip) {
        try {
          const result=await readPublication(cursor,packet.signer,batch.data,pending.signedTxHash)
          verified(result)
          return
        } catch (error) {
          if (error instanceof PaymentRejected) saveEvidence('personal-da-submission',{...pending,rejected:true})
          if (!(error instanceof UnmatchedBlock)) throw error
        }
        cursor++
        saveEvidence('personal-da-submission',{...pending,fromHeight:cursor})
      }
      await pause(4000)
    }
    throw Error('Publication not yet confirmed. Run npm run me:da -- --resume without re-signing.')
  }

  async function prepare(submit:boolean) {
    console.log('Prepared packet:',saveEvidence('personal-da-packet',packet))
    const previous=saved()
    if (submit && previous && !previous.rejected) return follow()
    const {balance,request}=await preparePayment(batch)
    console.log('ME-DA signer',packet.signer,'balance',String(balance),denom)
    if (!request) {
      if (submit) throw Error('DA account not funded. No submission.')
      console.log('No DA funds. This command has not signed or broadcast anything.')
      return
    }
    const data={...packet,fee:{gasLimit:String(request.fee.gasLimit),amount:request.fee.amount},
      signDoc:Buffer.from(request.document).toString('base64')}
    if (!submit) {
      console.log('Unsigned Cosmos SignDoc:',saveEvidence('personal-da-request',data))
      return
    }
    const sig=readFileSync(join(dataDir,'personal-da-signature.hex'),'utf8').trim()
    if (!/^0x[a-f0-9]{128}$/i.test(sig)) throw Error('Expected a 64-byte r || s signature.')
    const tx=await signedBatch(request,batch.key,batch.data,hexToBytes(sig as Hex))
    const pending={commitment:packet.commitment,fromHeight:height+1,
      signedTxHash:tx.signedTxHash,blobTxHash:tx.blobTxHash}
    saveEvidence('personal-da-submission',pending)
    try {
      const id=await submitBatch(tx)
      console.log('ME-DA CheckTx accepted',id,'waiting for the matching block')
    } catch(error) {
      // A network timeout is ambiguous. Only a definitive rejection permits another submission.
      if (error instanceof PaymentRejected) saveEvidence('personal-da-submission',{...pending,rejected:true})
      throw error
    }
    await follow()
  }

  console.log('ME-DA',packet.networkId,'tip',height,'bytes',packet.size,'commitment',packet.commitment)
  if (command==='--height') verified(await read(Number(process.argv[3])))
  else if (command==='--resume') await follow()
  else if (!command || command==='--submit') await prepare(command==='--submit')
  else throw Error('Expected no option, --height N, --inspect PAYMENT_HASH, --submit, or --resume.')
}
