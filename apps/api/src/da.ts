import { createHash } from 'node:crypto'
import { bech32 } from '@scure/base'
import { BinaryReader, BinaryWriter } from 'cosmjs-types/binary'
import { TxBody, TxRaw } from 'cosmjs-types/cosmos/tx/v1beta1/tx'
import { encodePacked, hexToBytes, stringToHex, type Hex } from 'viem'
import type { Scope, Target, ToolReceipt } from '../../../packages/schema/index.ts'
import { agentKey } from './chain.ts'
import type { Checkpoint } from './memory.ts'

// V0 user namespace: version, 18 zero bytes, then the ten-byte application ID.
export const namespace=Buffer.concat([Buffer.alloc(19),Buffer.from('MemoAnchor')])
export const paymentType='/celestia.blob.v1.MsgPayForBlobs'
export const sha256=(...parts:Uint8Array[])=>createHash('sha256').update(Buffer.concat(parts)).digest()
export const cosmosAddress=(compressedKey:Uint8Array)=>bech32.encode('me',
  bech32.toWords(createHash('ripemd160').update(sha256(compressedKey)).digest()))

// Exactly one sparse share. No note text, salts, query, model response or identity data.
export function encodeBatch(target:Target,scope:Scope,versions:Checkpoint[],receipt:ToolReceipt) {
  const last=versions.at(-1)
  if (!last || versions.length>4 || !receipt.txHash || receipt.version!==last.version || receipt.root!==last.root)
    throw Error('Expected one to four signed consecutive snapshots and an attestation for the last one.')
  for (const [i,v] of versions.entries()) {
    if (v.owner!==scope.owner || v.agentId!==scope.agentId ||
        (i && (v.parentRoot!==versions[i-1].root || v.version!==versions[i-1].version+1)))
      throw Error('Wrong agent or broken snapshot chain.')
  }
  if (receipt.owner!==scope.owner || receipt.agentId!==scope.agentId) throw Error('Wrong receipt owner or agent.')
  const header=encodePacked(['bytes8','uint32','address','address','bytes32','uint64','uint8'],
    [stringToHex('MEMO-DA1'),target.chainId,target.registry,scope.owner,agentKey(scope.agentId),
      BigInt(last.version),versions.length])
  const hashes:Hex[]=[...versions.flatMap(v=>[v.root,v.txHash]),receipt.digest,receipt.txHash]
  return Buffer.concat([hexToBytes(header),...hashes.map(h=>hexToBytes(h))])
}

// V0 sparse shares up to the 64-subtree threshold. With width one, each
// namespaced leaf is itself an NMT root. MemoAnchor publishes just one share.
// https://github.com/celestiaorg/go-square/blob/main/inclusion/commitment.go
export function shareCommitment(ns:Uint8Array,bytes:Uint8Array) {
  if (ns.length!==29 || ns[0]!==0 || !bytes.length || bytes.length>64*482-4)
    throw Error('Expected a V0 namespace and 1..64 shares.')
  const leaf=Uint8Array.of(0),branch=Uint8Array.of(1)
  let level:Buffer[]=[]
  for (let offset=0;offset<bytes.length;) {
    const share=Buffer.alloc(512)
    share.set(ns)
    const start=offset===0?34:30
    if (!offset) {
      share[29]=1
      share.writeUInt32BE(bytes.length,30)
    }
    share.set(bytes.subarray(offset,offset+512-start),start)
    level.push(sha256(leaf,ns,ns,sha256(leaf,ns,share)))
    offset+=512-start
  }
  while (level.length>1) {
    const next:Buffer[]=[]
    for(let i=0;i<level.length;i+=2)
      next.push(level[i+1]?sha256(branch,level[i],level[i+1]):level[i])
    level=next
  }
  return level[0]
}

export function describeBatch(data:Buffer) {
  return {networkId:'me-da' as const,namespace:namespace.toString('base64'),shareVersion:0 as const,
    size:data.length,commitment:shareCommitment(namespace,data).toString('base64'),
    sha256:sha256(data).toString('hex'),data:data.toString('base64')}
}

export function payForBlob(signer:string,bytes:Uint8Array,ns:Uint8Array=namespace) {
  const commitment=shareCommitment(ns,bytes)
  // MsgPayForBlobs field 8 contains the packed share versions.
  const value=BinaryWriter.create().uint32(10).string(signer).uint32(18).bytes(ns)
    .uint32(26).fork().uint32(bytes.length).ldelim().uint32(34).bytes(commitment)
    .uint32(66).fork().uint32(0).ldelim().finish()
  return {typeUrl:paymentType,value}
}

export function wrapBlob(tx:Uint8Array,bytes:Uint8Array,ns:Uint8Array=namespace) {
  const blob=BinaryWriter.create().uint32(10).bytes(ns.subarray(1)).uint32(18).bytes(bytes).finish()
  return Buffer.from(BinaryWriter.create().uint32(10).bytes(tx).uint32(18).bytes(blob)
    .uint32(26).string('BLOB').finish())
}

// A payment event by itself cannot establish that the expected bytes were published.
export function matchBatch(raw:Buffer,bytes:Uint8Array,signer?:string,ns:Uint8Array=namespace) {
  const reader=new BinaryReader(raw)
  if (reader.uint32()!==10) return null
  const signed=reader.bytes()
  if (!wrapBlob(signed,bytes,ns).equals(raw)) return null
  const tx=TxRaw.decode(signed)
  const {messages}=TxBody.decode(tx.bodyBytes)
  if (messages.length!==1 || messages[0].typeUrl!==paymentType) return null
  const pay=new BinaryReader(messages[0].value)
  if (pay.uint32()!==10) return null
  const payer=pay.string()
  if (signer && payer!==signer) return null
  if (!Buffer.from(messages[0].value).equals(payForBlob(payer,bytes,ns).value)) return null
  return {signer:payer,signedTxHash:sha256(signed).toString('hex').toUpperCase(),blobTxHash:sha256(raw).toString('hex').toUpperCase()}
}
