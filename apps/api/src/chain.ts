import {
  BaseError, ContractFunctionRevertedError, createPublicClient, encodeFunctionData,
  encodeErrorResult, getAddress, http, keccak256, parseEventLogs, stringToHex,
  TransactionReceiptNotFoundError, type Abi, type Address, type Hex, type PublicClient
} from 'viem'
import artifact from '../../../contracts/MemoryRegistry.json' with { type: 'json' }
import type { Scope, Target, Tx } from '../../../packages/schema/index.ts'
import { Problem, conflict, unavailable } from './errors.ts'

export const abi = artifact.abi as Abi
export const bytecode = artifact.bytecode as Hex
export const agentKey = (id: string) => keccak256(stringToHex(id))
export const clientFor = (url: string) =>
  createPublicClient({ transport: http(url, { timeout: 8000, retryCount: 2, batch: true }), cacheTime: 0 })

export type Commitment = Scope & {
  version: number; root: Hex; operationId: Hex; digest?: Hex
}
export type Confirmed = { blockNumber: string; txHash: Hex }
const same = (a: string, b: string) => a.toLowerCase() === b.toLowerCase()

function callSpec(c: Commitment) {
  const agent = agentKey(c.agentId)
  if (c.digest) return {
    functionName: 'approve' as const,
    args: [agent, BigInt(c.version), c.root, c.operationId, c.digest] as const
  }
  return {
    functionName: 'append' as const,
    args: [agent, BigInt(c.version - 1), c.root, c.operationId] as const
  }
}

export class Registry {
  client: PublicClient
  target: Target
  private genesis?: Hex
  private checking?: Promise<void>
  constructor(client: PublicClient, target: Target, genesis?: Hex) {
    this.genesis = genesis
    this.client = client
    this.target = { ...target, registry: getAddress(target.registry) }
  }

  check() {
    // Share the same network probe among concurrent timeline and receipt reads.
    this.checking ??= this.inspect().finally(() => { this.checking = undefined })
    return this.checking
  }

  private async inspect() {
    const [id, code, first] = await Promise.all([
      this.client.getChainId(), this.client.getBytecode({ address: this.target.registry }),
      this.genesis ? this.client.getBlock({ blockNumber: 1n }) : undefined
    ])
    if (id !== this.target.chainId || !code || keccak256(code) !== artifact.runtimeHash ||
        (this.genesis && first?.hash !== this.genesis)) {
      throw new Problem(503, 'REGISTRY_MISMATCH', 'Check the network, registry address and deployed bytecode.')
    }
  }

  async head(scope: Scope, blockNumber?: bigint) {
    return Number(await this.client.readContract({
      abi, address: this.target.registry, functionName: 'head',
      args: [scope.owner, agentKey(scope.agentId)], blockNumber
    }))
  }

  async root(scope: Scope, version: number, blockNumber?: bigint) {
    return await this.client.readContract({
      abi, address: this.target.registry, functionName: 'rootAt',
      args: [scope.owner, agentKey(scope.agentId), BigInt(version)], blockNumber
    }) as Hex
  }

  transaction(c: Commitment): Tx {
    return {
      from: c.owner, to: this.target.registry,
      data: encodeFunctionData({ abi, ...callSpec(c) }), value: '0x0'
    }
  }

  async preflight(c: Commitment, at?: bigint) {
    await this.check()
    const blockNumber = at ?? await this.client.getBlockNumber()
    const tx = this.transaction(c)
    try {
      await this.client.simulateContract({
        abi, address: tx.to, account: tx.from, ...callSpec(c), blockNumber
      })
      return tx
    } catch (err) {
      const cause = err instanceof BaseError
        ? err.walk(e => e instanceof ContractFunctionRevertedError) : null
      const data = cause instanceof ContractFunctionRevertedError ? cause.data : undefined
      if (!data) unavailable()
      if (data.errorName === 'StaleVersion') {
        const [supplied, current] = data.args as [bigint, bigint]
        const historical = await this.root(c, Number(supplied), blockNumber)
        throw new Problem(409, 'STALE_VERSION', 'Refresh the current memory and prepare the operation again.', {
          version: Number(supplied), head: Number(current), canApprove: false,
          rootMatches: c.digest ? historical === c.root : null, blockNumber: blockNumber.toString(),
          revertData: encodeErrorResult({ abi, errorName: 'StaleVersion', args: [supplied, current] }),
          call: { ...tx, blockNumber: blockNumber.toString() }
        })
      }
      if (data.errorName === 'OperationUsed') conflict('OPERATION_USED', 'Confirm the previous transaction.')
      conflict('COMMITMENT_REJECTED', data.errorName)
    }
  }

  // Success alone is insufficient. Match the exact signer, destination, input and emitted commitment.
  async confirm(c: Commitment, txHash: Hex): Promise<Confirmed | null> {
    await this.check()
    const receipt = await this.client.getTransactionReceipt({ hash: txHash }).catch(err => {
      if (err instanceof TransactionReceiptNotFoundError) return null
      throw err
    })
    if (!receipt) return null
    const tx = this.transaction(c)
    const invalid = () => conflict('TX_MISMATCH', 'Transaction does not confirm this draft.')
    if (receipt.status !== 'success') conflict('TX_REVERTED', 'Transaction reverted. Reload the current version.')
    if (!receipt.to || !same(receipt.to, tx.to) || !same(receipt.from, c.owner)) invalid()
    const mined = await this.client.getTransaction({ hash: txHash })
    if (mined.input !== tx.data || mined.value !== 0n || mined.blockHash !== receipt.blockHash) invalid()
    const event = c.digest ? 'Approved' : 'Anchored'
    const logs = parseEventLogs({ abi, logs: receipt.logs, eventName: event, strict: true })
    const matched = logs.some(log => {
      const a = log.args as unknown as Record<string, string | bigint>
      return same(log.address, tx.to) && same(String(a.owner), c.owner)
        && a.agent === agentKey(c.agentId) && a.operation === c.operationId
        && a.version === BigInt(c.version) && a.root === c.root && a.digest === c.digest
    })
    if (!matched) invalid()
    return { blockNumber: receipt.blockNumber.toString(), txHash }
  }
}
