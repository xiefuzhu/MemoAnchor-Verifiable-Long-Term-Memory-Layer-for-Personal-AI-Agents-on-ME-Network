import assert from 'node:assert/strict'
import { readFileSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import solc from 'solc'
import {
  concatHex, decodeAbiParameters, decodeErrorResult, encodeAbiParameters, getAddress, keccak256, parseAbiParameters, type Hex
} from 'viem'
import { abi, clientFor, Registry } from '../src/chain.ts'
import { dataDir, env, network, registryAddress } from '../src/config.ts'
import { openBackup } from '../src/backup.ts'
import { samplePassword } from './meeting.ts'
import record from '../../../contracts/evidence/me-testnet-deployment.json' with { type: 'json' }
import { meTestnet } from './me-testnet.ts'
import artifact from '../../../contracts/MemoryRegistry.json' with { type: 'json' }

const read = (file: string) => ({
  content: readFileSync(new URL('../../../contracts/' + file, import.meta.url), 'utf8').replaceAll('\r\n', '\n')
})
const options = process.argv.slice(2)
const sample = options.includes('--sample')
const registry = sample ? getAddress(record.registry) : options.includes('--deployed') ? registryAddress() : undefined
const contract = registry ? 'LiveRehearsal' : 'RegistryRehearsal'
const helper = contract + '.sol'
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
const localRun = options.includes('--from-model')
const input = localRun
  ? join(dataDir, 'rehearsal-model', 'report.json')
  : new URL('../../../contracts/evidence/demo-values.json', import.meta.url)
async function sampleValues() {
  const file = (name: string) => JSON.parse(readFileSync(new URL('../../../fixtures/review/anvil/' + name + '.json', import.meta.url), 'utf8'))
  const { versions } = await openBackup(file('v3'), samplePassword)
  return {
    versionRoots: versions.map(v => v.root),
    oldDigest: file('summary').oldPreview.digest, approvedDigest: file('receipt').digest
  }
}
const { versionRoots, oldDigest, approvedDigest } = sample ? await sampleValues() : JSON.parse(readFileSync(input, 'utf8'))
assert.equal(versionRoots.length, 3)
const argsData = registry
  ? encodeAbiParameters(parseAbiParameters('address, bytes32[3], bytes32, bytes32'), [registry, versionRoots, oldDigest, approvedDigest])
  : encodeAbiParameters(parseAbiParameters('bytes32[3], bytes32, bytes32'), [versionRoots, oldDigest, approvedDigest])
const data = concatHex([('0x' + output.contracts[helper][contract].evm.bytecode.object) as Hex, argsData])
const { rpc, chainId } = sample ? { rpc: env.ME_RPC_URL || 'http://118.175.0.249:8545', chainId: record.chainId } : network()
const client = registry ? (await meTestnet({ rpc, chainId })).client : clientFor(rpc)
assert.equal(await client.getChainId(), chainId)
const height = options.find(arg => !arg.startsWith('--'))
const block = height
  ? await client.getBlock({ blockNumber: BigInt(height) })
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
async function verifyTransientCaller(data: Hex) {
  if (!registry) return
  const caller = decodeAbiParameters(parseAbiParameters('bytes32, uint64, bool, bytes, bool, address'), data)[5]
  const live = new Registry(client, { registry, chainId })
  await live.check()
  const persistedHead = await live.head({ owner: caller, agentId: 'release-demo' }, block.number)
  assert.equal(persistedHead, 0)
  return { registry, caller, persistedHead, wrongRootRejected: true, replayRejected: true }
}
const report = {
  method: 'eth_call', persisted: false, chainId, block: String(block.number), blockHash: block.hash,
  ...(sample ? { inputsFrom: 'fixtures/review/anvil', versionRoots, oldDigest, approvedDigest, simulatedAgentId: 'release-demo' } : {}),
  ...await verifyTransientCaller(result.data),
  blockTime: new Date(Number(block.timestamp) * 1000).toISOString(), runtimeHash,
  rehearsalInitCodeHash: keccak256(data), inputHash: keccak256(argsData), historicalRootMatched, staleResult: errorName,
  supplied: 2, current: Number(head), revertData, currentAccepted, rawResult: result.data
}
const filename = sample ? 'sample-simulation.json' : registry ? 'deployed-simulation.json' : 'network-simulation.json'
writeFileSync(join(dataDir, filename), JSON.stringify(report, null, 2) + '\n')
if (sample) {
  console.log('ME Hub testnet / eth_call / block', report.block)
  console.log('Registry', registry)
  console.log('Three memory roots and two publication digests from the verified local recording.')
  console.log('Historical v2 root matched. Rejected StaleVersion(2, 3), wrong root and replay.')
  console.log('Current approval accepted in simulation. Report saved to .local/' + filename)
} else console.log(report)
console.log('Read-only simulation. The meeting versions and approval were not persisted.')
