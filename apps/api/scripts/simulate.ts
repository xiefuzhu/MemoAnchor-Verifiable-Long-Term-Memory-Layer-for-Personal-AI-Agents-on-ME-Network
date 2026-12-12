import assert from 'node:assert/strict'
import { readFileSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import solc from 'solc'
import {
  concatHex, decodeAbiParameters, decodeErrorResult, encodeAbiParameters, keccak256, parseAbiParameters, type Hex
} from 'viem'
import { abi, clientFor } from '../src/chain.ts'
import { dataDir, network } from '../src/config.ts'
import artifact from '../../../contracts/MemoryRegistry.json' with { type: 'json' }

const read = (file: string) => ({
  content: readFileSync(new URL('../../../contracts/' + file, import.meta.url), 'utf8').replaceAll('\r\n', '\n')
})
const helper = 'RegistryRehearsal.sol'
const output = JSON.parse(solc.compile(JSON.stringify({
  language: 'Solidity',
  sources: { [helper]: read(helper), 'MemoryRegistry.sol': read('MemoryRegistry.sol') },
  settings: {
    optimizer: { enabled: true, runs: 200 }, evmVersion: 'paris',
    outputSelection: { '*': { '*': ['evm.bytecode.object'] } }
  }
})))
const errors = output.errors?.filter((error: {severity: string}) => error.severity === 'error')
if (errors?.length) throw Error(errors[0].formattedMessage)
const localRun = process.argv[2] === '--from-model'
const input = localRun
  ? join(dataDir, 'rehearsal-model', 'report.json')
  : new URL('../../../contracts/evidence/demo-values.json', import.meta.url)
const { versionRoots, oldDigest, approvedDigest } = JSON.parse(readFileSync(input, 'utf8'))
assert.equal(versionRoots.length, 3)
const argsData = encodeAbiParameters(parseAbiParameters('bytes32[3], bytes32, bytes32'), [versionRoots, oldDigest, approvedDigest])
const data = concatHex([('0x' + output.contracts[helper].RegistryRehearsal.evm.bytecode.object) as Hex, argsData])
const { rpc, chainId } = network()
const client = clientFor(rpc)
assert.equal(await client.getChainId(), chainId)
const block = !localRun && process.argv[2]
  ? await client.getBlock({ blockNumber: BigInt(process.argv[2]) })
  : await client.getBlock()
const result = await client.call({ data, blockNumber: block.number })
assert(result.data, 'The endpoint did not return a contract creation simulation result')
const [runtimeHash, head, historicalRootMatched, revertData, currentAccepted] = decodeAbiParameters(
  parseAbiParameters('bytes32, uint64, bool, bytes, bool'), result.data
)
const { errorName, args } = decodeErrorResult({ abi, data: revertData })
assert.equal(runtimeHash, artifact.runtimeHash)
assert.equal(head, 3n)
assert.equal(historicalRootMatched, true)
assert.equal(errorName, 'StaleVersion')
assert.deepEqual(args, [2n, 3n])
assert.equal(currentAccepted, true)
const report = {
  method: 'eth_call', persisted: false, chainId, block: String(block.number), blockHash: block.hash,
  blockTime: new Date(Number(block.timestamp) * 1000).toISOString(), runtimeHash,
  rehearsalInitCodeHash: keccak256(data), inputHash: keccak256(argsData), historicalRootMatched, staleResult: errorName,
  supplied: 2, current: Number(head), revertData, currentAccepted, rawResult: result.data
}
writeFileSync(join(dataDir, 'network-simulation.json'), JSON.stringify(report, null, 2) + '\n')
console.log(report)
console.log('Read-only simulation. No deployed address or transaction was created.')
