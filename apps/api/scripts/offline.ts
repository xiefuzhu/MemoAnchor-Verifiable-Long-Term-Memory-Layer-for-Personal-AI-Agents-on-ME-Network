// Optional self-contained inference with a local llama.cpp server and a GGUF model.
import { spawn } from 'node:child_process'
import { once } from 'node:events'
import { setTimeout as pause } from 'node:timers/promises'
import { randomBytes } from 'node:crypto'
import { existsSync } from 'node:fs'
import { createServer } from 'node:net'
import { env } from '../src/config.ts'

const exe = env.LLAMA_SERVER_PATH
const model = env.LOCAL_MODEL_FILE
if (!exe || !model || !existsSync(exe) || !existsSync(model)) {
  throw Error('Set LLAMA_SERVER_PATH and LOCAL_MODEL_FILE in apps/api/.env to the local llama-server executable and GGUF file.')
}
const socket = createServer()
socket.listen(0, '127.0.0.1')
await once(socket, 'listening')
const address = socket.address()
if (!address || typeof address === 'string') throw Error('No local inference port available')
const port = address.port
await new Promise<void>(resolve => socket.close(() => resolve()))
const key = randomBytes(24).toString('hex')
const child = spawn(exe, [
  '-m', model, '-c', '4096', '-t', '6', '-np', '1', '--host', '127.0.0.1', '--port', String(port),
  '--alias', 'memoanchor-local', '--no-ui', '--no-warmup', '--log-disable'
], { windowsHide: true, stdio: ['ignore', 'ignore', 'inherit'], env: { ...env, LLAMA_API_KEY: key } })
const close = () => { if (!child.killed) child.kill() }
process.once('exit', close)
await once(child, 'spawn')
try {
  const url = 'http://127.0.0.1:' + port
  for (let i = 0; i <= 200; i++) {
    if (child.exitCode !== null) throw Error('Local inference process stopped during startup.')
    const ready = await fetch(url + '/health', { headers: { authorization: 'Bearer ' + key } })
      .then(r => r.ok).catch(() => false)
    if (ready) break
    if (i === 200) throw Error('Local model startup timed out')
    await pause(200)
  }
  env.MODEL_BASE_URL = url + '/v1'
  env.MODEL_NAME = 'memoanchor-local'
  env.MODEL_API_KEY = key
  env.MODEL_FORMAT = 'llama'
  if (process.argv.includes('--record')) {
    await import('./record.ts')
    close()
  } else if (process.argv.includes('--me') || process.argv.includes('--serve')) {
    for (const signal of ['SIGINT', 'SIGTERM'] as const) process.once(signal, close)
    if (process.argv.includes('--me')) await import('../src/start.ts')
    else await import('./dev.ts')
  } else {
    process.argv.push('--model')
    await import('./demo.ts')
    close()
  }
} catch (err) {
  close()
  throw err
}
