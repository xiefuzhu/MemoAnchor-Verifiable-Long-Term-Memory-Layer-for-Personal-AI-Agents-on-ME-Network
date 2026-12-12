// Prepare deployment for a connected wallet. This command never broadcasts.
import { getAddress, numberToHex } from 'viem'
import { writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { dataDir, network } from '../src/config.ts'
import { bytecode, clientFor } from '../src/chain.ts'

const { rpc, chainId } = network()
const client = clientFor(rpc)
if (await client.getChainId() !== chainId) throw Error('Unexpected network')
if (!process.argv[2]?.startsWith('0x')) throw Error('Pass the EVM address shown by the signing wallet.')
const from = getAddress(process.argv[2])
const gas = await client.estimateGas({ account: from, data: bytecode })
const [gasPrice, balance] = await Promise.all([client.getGasPrice(), client.getBalance({address: from})])
const request = { chainId, method: 'eth_sendTransaction', params: [{ from, data: bytecode, value: '0x0' }] }
const output = join(dataDir, 'unsigned-deployment.json')
writeFileSync(output, JSON.stringify(request, null, 2))
console.log({ chainId, from, gas: numberToHex(gas), gasPrice: String(gasPrice),
  estimatedCostBaseUnits: String(gas * gasPrice), balanceBaseUnits: String(balance), output })
console.log('Unsigned request only. Review the target network and wallet fee before signing.')
