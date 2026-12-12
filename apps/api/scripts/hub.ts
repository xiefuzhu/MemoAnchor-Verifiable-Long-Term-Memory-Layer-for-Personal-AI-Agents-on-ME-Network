import assert from 'node:assert/strict'
import { createHash } from 'node:crypto'
import { formatUnits, type Hex, type PublicClient } from 'viem'
import { toMe } from '../src/identity.ts'

const rpc = 'https://beta-hub-26657.explorer-testnet.me'
const rest = 'https://beta-hub-1317.explorer-testnet.me/cosmos/tx/v1beta1/txs/'
type Result = { code: number; gas_used: string; events: { type: string; attributes: { key: string; value: string }[] }[] }
type Block = {
  block_id: { hash: string }
  block: { header: { height: string; time: string; chain_id: string }; data: { txs: string[] } }
}
async function read(url: string) {
  const response = await fetch(url, { signal: AbortSignal.timeout(12000) })
  if (!response.ok) throw Error('ME Hub returned HTTP ' + response.status)
  const body = await response.json()
  if (body.error) throw Error('ME Hub query failed at ' + url)
  return body
}
const matches = (result: Result, evmHash: string) =>
  result.events.some(event => event.type === 'ethereum_tx' &&
    event.attributes.some(a => a.key === 'ethereumTxHash' && a.value === evmHash))

// These registry calls send zero value. On ME Hub the initial fee and refund
// settle in whole umec (8 decimals), while EVM gas arithmetic uses 18 decimals.
function registryFee(result: Result, sender: string) {
  let charged = 0n, refunded = 0n
  for (const e of result.events) {
    const attributes = Object.fromEntries(e.attributes.map(a => [a.key, a.value]))
    if (e.type === 'tx' && attributes.fee && /^\d+umec$/.test(attributes.fee)) {
      charged += BigInt(attributes.fee.slice(0, -4))
    }
    if (e.type === 'transfer' && attributes.recipient === sender && /^\d+umec$/.test(attributes.amount)) {
      refunded += BigInt(attributes.amount.slice(0, -4))
    }
  }
  assert(charged > 0n && refunded <= charged, 'Missing ME Hub fee or invalid refund')
  return { chargedUmec: String(charged), refundedUmec: String(refunded), feeTestMEC: formatUnits(charged - refunded, 8) }
}

// Tendermint and EVM identify the same write by different hashes. Resolve the
// transaction at its actual block index. Keep the public REST view as a fallback.
export async function checkHub(client: PublicClient, evmHash: Hex, knownId?: string) {
  const receipt = await client.getTransactionReceipt({ hash: evmHash })
  assert.equal(receipt.status, 'success')
  const height = String(receipt.blockNumber)
  const blockHash = receipt.blockHash
  const gasUsed = String(receipt.gasUsed)
  const block = await client.getBlock({ blockNumber: receipt.blockNumber })
  assert.equal(block.hash, blockHash)
  const data = await Promise.all([
    read(rpc + '/block?height=' + height), read(rpc + '/block_results?height=' + height)
  ]).catch(error => {
    if (!knownId) throw error
    return null
  })
  let id: string, result: Result, source: string
  if (data) {
    const b: Block = data[0].result
    const results: Result[] = data[1].result.txs_results
    assert.equal(b.block.header.chain_id, 'mechain_400-1')
    assert.equal(b.block.header.height, height)
    assert.equal(data[1].result.height, height)
    assert.equal('0x' + b.block_id.hash.toLowerCase(), blockHash)
    const index = results.findIndex(row => matches(row, evmHash))
    assert(index >= 0, 'No matching Ethereum transaction at ME Hub block ' + height)
    id = createHash('sha256').update(Buffer.from(b.block.data.txs[index], 'base64')).digest('hex').toUpperCase()
    result = results[index]
    source = rpc + '/tx?hash=0x' + id
  } else {
    id = knownId!
    source = rest + id
    const tx = (await read(source)).tx_response
    assert.equal(tx.height, height)
    assert.equal(tx.txhash, id)
    result = tx
  }
  if (knownId) assert.equal(id, knownId)
  assert.equal(result.code, 0)
  assert.equal(result.gas_used, gasUsed)
  assert(matches(result, evmHash))
  return {
    height, blockHash, time: new Date(Number(block.timestamp) * 1000).toISOString(),
    evmHash, hubHash: id, gasUsed, ...registryFee(result, toMe(receipt.from)),
    source, url: rest + id
  }
}
