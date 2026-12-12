import { getAddress, getContractAddress, keccak256, parseTransaction, recoverTransactionAddress,
  type Address, type Hex, type PublicClient, type TransactionSerializedLegacy } from 'viem'
import { generatePrivateKey, privateKeyToAccount } from 'viem/accounts'
import { bytecode, Registry } from '../src/chain.ts'
import { firstCommitment, inspectDeployment, verifyFirstWrite } from './registry-deployment.ts'

const chainId = 400
const gasPrice = 1_000_000_000n
const limits = [500_000n, 200_000n]
export const maxCost = (limits[0] + limits[1]) * gasPrice
export type Pair = { owner: Address; registry: Address; chainId: number; deploy: Hex; write: Hex }

// A fresh signer is used once, for exactly these two deterministic calls. No key
// reaches disk. Neither the Deployer nor its synthetic agent has admin rights.
export async function preparePair(client: PublicClient): Promise<Pair> {
  const a = privateKeyToAccount(generatePrivateKey())
  const owner = a.address
  const registry = getContractAddress({ from: owner, nonce: 0n })
  const tx = { type: 'legacy', gasPrice, value: 0n, chainId } as const
  const deploy = await a.signTransaction({ ...tx, nonce: 0, gas: limits[0], data: bytecode })
  const c = firstCommitment(chainId, registry, owner, keccak256(deploy))
  const chain = new Registry(client, { chainId, registry })
  const write = await a.signTransaction({
    ...tx, nonce: 1, gas: limits[1], to: registry, data: chain.transaction(c).data
  })
  return { owner, chainId, registry, deploy, write }
}

export async function checkPair(client: PublicClient, pair: Pair) {
  const { owner, registry, deploy, write } = pair
  if (pair.chainId !== chainId || getContractAddress({ from: owner, nonce: 0n }) !== registry) {
    throw Error('Expected a fresh ME testnet deployment account.')
  }
  const deploymentHash = keccak256(deploy)
  const commitment = firstCommitment(chainId, registry, owner, deploymentHash)
  const chain = new Registry(client, { chainId, registry })
  const expectedWrite = chain.transaction(commitment)
  for (const [nonce, serializedTransaction] of [deploy, write].entries()) {
    const tx = parseTransaction(serializedTransaction)
    if (tx.type !== 'legacy') throw Error('Unexpected transaction format.')
    const sender = await recoverTransactionAddress({ serializedTransaction: serializedTransaction as TransactionSerializedLegacy })
    const to = tx.to && getAddress(tx.to)
    if (sender !== owner || tx.chainId !== chainId || tx.nonce !== nonce ||
        tx.gas !== limits[nonce] || tx.gasPrice !== gasPrice || (tx.value ?? 0n) !== 0n ||
        to !== (nonce ? registry : undefined) || tx.data !== (nonce ? expectedWrite.data : bytecode)) {
      throw Error('The signed testnet pair differs from the pinned deployment and isolated probe.')
    }
  }
  return { deploymentHash, writeHash: keccak256(write), commitment }
}

async function submit(client: PublicClient, signed: Hex, send: boolean) {
  const hash = keccak256(signed)
  if (send) {
    const result = await client.sendRawTransaction({ serializedTransaction: signed })
    if (result !== hash) throw Error('Unexpected transaction hash from RPC.')
  }
  return await client.waitForTransactionReceipt({ hash, timeout: 90000, pollingInterval: 2000, checkReplacement: false })
}

export async function runPair(client: PublicClient, pair: Pair, onDeployed: (address: Address) => void) {
  const { deploymentHash, writeHash, commitment } = await checkPair(client, pair)
  if (await client.getChainId() !== chainId) throw Error('Wrong chain.')
  const pending = () => client.getTransactionCount({ address: pair.owner, blockTag: 'pending' })
  const nonce = await pending()
  if (nonce === 0) {
    const balance = await client.getBalance({ address: pair.owner })
    if (balance < maxCost) throw Error('Awaiting test-only funds.')
  }
  const creation = await submit(client, pair.deploy, nonce === 0)
  const { chain, deploymentBlock } = await inspectDeployment(client, chainId, pair.owner, deploymentHash)
  if (chain.target.registry !== pair.registry) throw Error('Wrong contract address.')
  onDeployed(chain.target.registry)
  const needsWrite = await pending() === 1
  if (needsWrite) await chain.preflight(commitment)
  const firstWrite = await submit(client, pair.write, needsWrite)
  const proof = await verifyFirstWrite(chain, deploymentHash, commitment, writeHash)
  return { ...proof, deploymentBlock, deploymentBlockHash: creation.blockHash, writeBlockHash: firstWrite.blockHash,
    deployGasUsed: String(creation.gasUsed), writeGasUsed: String(firstWrite.gasUsed) }
}
