import { readFileSync, writeFileSync } from 'node:fs'
import solc from 'solc'
import { keccak256, type Hex } from 'viem'

const source = 'MemoryRegistry.sol'
const contracts = new URL('../../../contracts/', import.meta.url)
const settings = {
  optimizer: { enabled: true, runs: 200 },
  evmVersion: 'paris',
  outputSelection: { '*': { '*': ['abi', 'evm.bytecode.object', 'evm.deployedBytecode.object'] } }
}
const result = JSON.parse(solc.compile(JSON.stringify({
  language: 'Solidity',
  sources: { [source]: { content: readFileSync(new URL(source, contracts), 'utf8').replaceAll('\r\n', '\n') } },
  settings
})))
for (const error of result.errors ?? []) {
  if (error.severity === 'error') throw Error(error.formattedMessage)
  console.warn(error.formattedMessage)
}
const { abi, evm } = result.contracts[source].MemoryRegistry
const bytecode = '0x' + evm.bytecode.object
const runtimeHash = keccak256(('0x' + evm.deployedBytecode.object) as Hex)
const artifact = { compiler: solc.version(), evmVersion: settings.evmVersion, abi, bytecode, runtimeHash }
writeFileSync(new URL('MemoryRegistry.json', contracts), JSON.stringify(artifact, null, 2) + '\n')
console.log('Compiled', source, artifact.compiler, 'runtime hash', runtimeHash)
