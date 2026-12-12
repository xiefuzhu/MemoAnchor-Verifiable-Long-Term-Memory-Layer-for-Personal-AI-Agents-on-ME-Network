# Verify a meeting on a second computer

This folder contains only fictional meeting data. The sample password is `public-demo-only`. It is intentionally public. Use a separate password for any private backup.

## Verify the signed meeting on ME

Run `npm ci` and `npm run me:review` from `apps/api` with Node.js 24.12+. See [the signed meeting guide](me/README.md) for the five public samples, [four signed transactions](me/transactions.json) and [one approval checked at two blocks](me/window.json). The testnet RPC must retain historical execution state. The original signing wallet and model are not needed.

Use `npm run me:reader` to keep the verified samples available on loopback port 8788. In addition to the files used below, you can open `/review/transactions.json` and `/review/window.json`. Each reader has its own wallet address, registry and evidence. Keep the signed samples and local checkpoint separate.

## Restore the local checkpoint

Use Node.js 24.12 or later. Run these commands from a new copy of the repository.

```bash
cd apps/api
npm ci
npm run sample:review
```

The reader starts an empty Anvil chain, imports [the recorded blocks and receipts](anvil/anvil-state.gz) and checks the deployed bytecode. It creates a fresh in-memory database. It decrypts the backups, replays the rule changes, recomputes the salted Merkle roots and checks the recorded transactions. It also reissues the original v2 approval call against the restored v3 state. The checkpoint is a **local reproduction**. The original model run used llama.cpp with Qwen2.5 1.5B Instruct. Replay requires no model or signing key.

| File | Expected result | Meaning |
| --- | --- | --- |
| [v2](anvil/v2.json) | `historical` | The root matches v2. The head is 3. This archive stays read-only. |
| [v3](anvil/v3.json) | `current` | All three roots match. The reader imports the current history and cannot sign. |
| [Edited source](anvil/tampered.json) | `mismatch` | The password works. A changed utterance breaks the evidence. |
| [Inbox receipt](anvil/receipt.json) | `verified` | Both approval and delivery match the Approved event. |
| [Edited delivery](anvil/receipt-altered.json) | `mismatch` | The approved copy matches. A delivered quote was changed. |

[summary.json](anvil/summary.json) identifies the owner, agent, registry and transaction hashes. Compare `oldPreview.internal` and `restoredPreview.internal` to see the same extraction. Compare their `draft` fields to see the effect of restoring the name rule. `stale.call` contains the original sender, target, calldata and block. It was a read-only `eth_call` and has no transaction hash.

## Try a different input

Start `npm run me:reader` for the ME recording or `npm run sample:reader` for the local checkpoint from `apps/api`. Run one service at a time on port 8788. This uses a disposable database and imports v3 on startup. Open a second Git Bash terminal. Change `name` below to `v3`, `tampered`, `receipt` or `receipt-altered` to compare outcomes.

```bash
node --input-type=module <<'JS'
const base = 'http://127.0.0.1:8788'
const load = async name => (await fetch(base + '/review/' + name + '.json')).json()
const { owner, agentId } = await load('summary')
const name = 'v2'
const file = await load(name)
const input = name.startsWith('receipt')
  ? { receipt: file }
  : { backup: file, password: 'public-demo-only' }
const response = await fetch(base + '/verify', {
  method: 'POST',
  headers: { 'Content-Type': 'application/json' },
  body: JSON.stringify({ owner, agentId, ...input })
})
const { versions, ...result } = await response.json()
console.log(result)
JS
```

The same server exposes `GET /history?owner=…&agentId=…` and `GET /extraction?extractionId=…`. The reader has no wallet operations. Its inbox starts empty because the publisher exports a separate receipt. Press Ctrl+C to stop.

## Record a fresh local run

Configure [local inference](../../apps/api/README.md) and run `npm run sample:record`. Use the printed evidence directory in `npm run sample:review -- --dir "DIRECTORY"`. Each new run uses fresh accounts and salts. Do not mix data from different runs.

## Replay the same commitments on ME

Run `npm run me:sample` to verify the local recording and pass those three memory roots and two approval digests into a read-only call against the shared ME registry. Use `npm run me:sample -- 5803404` to reproduce [the recorded result](../../contracts/evidence/me-sample-simulation.json) if your RPC retains historical state. The transient helper uses its own address and the agent ID `release-demo`. Its state is discarded. Compare `historicalRootMatched`, `staleResult`, `currentAccepted` and `persistedHead`. No model, wallet, configuration or test funds are required.

For signed ME evidence, use the [network guide](../../contracts/README.md#shared-me-testnet-registry). Anvil addresses and transaction hashes apply only to the local checkpoint.
