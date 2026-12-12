import { spawn } from 'node:child_process'
import { createServer } from 'node:net'
import { once } from 'node:events'
import { fileURLToPath } from 'node:url'
import { setTimeout as pause } from 'node:timers/promises'
import { createWalletClient, http, type Address, type Hex } from 'viem'
import { foundry } from 'viem/chains'
import { Registry, bytecode, clientFor } from '../src/chain.ts'
import type { Tx } from '../../../packages/schema/index.ts'

export async function startAnvil() {
  const os = process.platform
  const arch = process.arch === 'x64' ? 'amd64' : process.arch
  const binary = os === 'win32' ? 'anvil.exe' : 'anvil'
  const path = fileURLToPath(new URL('../node_modules/@foundry-rs/anvil-' + os + '-' + arch + '/bin/' + binary, import.meta.url))
  const socket = createServer()
  socket.listen(0, '127.0.0.1')
  await once(socket, 'listening')
  const address = socket.address()
  if (!address || typeof address === 'string') throw Error('Failed to select a loopback port')
  const port = address.port
  await new Promise<void>(resolve => socket.close(() => resolve()))
  const child = spawn(path, ['--host','127.0.0.1','--port',String(port),'--silent','--mnemonic-random','--accounts','2'],
    { windowsHide: true, stdio: ['ignore','ignore','inherit'] })
  const close = () => { if (!child.killed) child.kill(); process.off('exit', close) }
  process.once('exit', close)
  await once(child, 'spawn')
  const rpc = 'http://127.0.0.1:' + port
  const client = clientFor(rpc)
  try {
    for (let i = 0; i < 80; i++) {
      if (child.exitCode !== null) throw Error('Anvil exited during startup')
      if (await client.getChainId().catch(() => 0) === foundry.id) break
      await pause(75)
    }
    if (await client.getChainId() !== foundry.id) throw Error('Unexpected local EVM network.')
    return { rpc, client, close }
  } catch (e) {
    close()
    throw e
  }
}

export async function startLocalChain() {
  const { rpc, client, close } = await startAnvil()
  try {
    const wallet = createWalletClient({ chain: foundry, transport: http(rpc, { retryCount: 0 }) })
    const [owner, other] = await wallet.getAddresses()
    const deploymentHash = await wallet.deployContract({ account: owner, abi: [], bytecode })
    const receipt = await client.waitForTransactionReceipt({ hash: deploymentHash, pollingInterval: 50, timeout: 10000 })
    if (receipt.status !== 'success' || !receipt.contractAddress) throw Error('Local deployment failed')
    const chain = new Registry(client, { chainId: foundry.id, registry: receipt.contractAddress })
    await chain.check()
    async function send(tx: Tx, signer: Address = owner): Promise<Hex> {
      const hash = await wallet.sendTransaction({ account: signer, to: tx.to, data: tx.data })
      await client.waitForTransactionReceipt({ hash, pollingInterval: 50, timeout: 10000 })
      return hash
    }
    return { rpc, chain, owner, other, send, close, deploymentHash }
  } catch (e) {
    close()
    throw e
  }
}

export type LocalChain = Awaited<ReturnType<typeof startLocalChain>>
