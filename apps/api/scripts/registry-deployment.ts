import { getAddress, type Address, type Hex, type PublicClient } from 'viem'
import { bytecode, Registry, type Commitment } from '../src/chain.ts'
import { hashOf } from '../src/hashing.ts'

export async function inspectDeployment(client: PublicClient, chainId: number, owner: Address, deploymentHash: Hex) {
  const [creation, deployed] = await Promise.all([
    client.getTransaction({ hash: deploymentHash }),
    client.getTransactionReceipt({ hash: deploymentHash })
  ])
  const registry = deployed.contractAddress
  if (deployed.status !== 'success' || !registry || creation.to || creation.input !== bytecode ||
      getAddress(creation.from) !== owner || getAddress(deployed.from) !== owner ||
      creation.value !== 0n || deployed.blockHash !== creation.blockHash) {
    throw Error('Expected the pinned MemoryRegistry deployed directly by the selected wallet.')
  }
  const chain = new Registry(client, { chainId, registry })
  await chain.check()
  return { chain, registry, deploymentBlock: String(deployed.blockNumber) }
}

// Derive the probe solely from public deployment data so a refresh can never
// change the operation during a pending transaction. No personal notes are involved.
export function firstCommitment(chainId: number, registry: Address, owner: Address, deploymentHash: Hex): Commitment {
  const operationId = hashOf('registry-connectivity-v1', { chainId, registry: getAddress(registry), owner, deploymentHash })
  const agentId = 'connectivity-' + operationId.slice(2, 14)
  return { owner, agentId, version: 1, operationId,
    root: hashOf('network-probe', { chainId, registry: getAddress(registry), owner, agentId, operationId }) }
}

export async function verifyFirstWrite(chain: Registry, deploymentHash: Hex, c: Commitment, hash: Hex) {
  const confirmed = await chain.confirm(c, hash)
  if (!confirmed) throw Error('Write is pending. Keep the original transaction hash and retry verification.')
  const root = await chain.root(c, 1)
  if (root !== c.root) throw Error('Read-back mismatch')
  return { ...chain.target, deploymentHash, ...c, ...confirmed, readBack: root }
}
