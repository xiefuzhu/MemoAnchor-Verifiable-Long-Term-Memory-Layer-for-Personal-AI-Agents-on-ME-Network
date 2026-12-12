# Local API

Run the following in `apps/api` with Node.js 24.12+.

```bash
npm ci
npm run dev
```

The disposable mode starts a private loopback Anvil process, deploys the registry and starts the API at `http://127.0.0.1:8787`. No wallet extension or API token is needed to replay the fixtures. Local chain state and the demonstration database last for the current session. Use the `demoOwner` value from `GET /health`. A restart creates a new wallet and chain.

See [frontend handoff](../../fixtures/README.md) and [wire types](../../packages/schema/index.ts). The default browser origin is `http://localhost:5173` or `http://127.0.0.1:5173`. Override with `WEB_ORIGIN` if needed.

## Use the deployed ME testnet registry

In a fresh checkout, run `npm run me:proof` after `npm ci` to verify the two public receipts. To start the API, copy `.env.example` to `.env` if missing. The example contains the shared testnet address. For an existing setup, copy only the public ME fields. Check the target with `npm run me:check`.

- `npm start` starts the persistent ME API. Set the model fields for chat-completion inference or use the synthetic fixture engine.
- `npm run start:offline` runs local llama.cpp inference with the persistent ME registry. The model stays local. Contract reads still need network access.
- `npm run me:simulate -- --deployed` checks the three-version policy against the deployed registry without sending transactions.

The browser must use its connected wallet for each real write. The temporary deployer cannot sign another transaction. The ME service exposes no `/dev/send` endpoint.

## Keep a populated session running

Use `npm run showcase` with the bundled sample, or `npm run showcase:offline` with a configured local model. Wait for the two URLs. The publisher is on port 8787 and the independent reader is on 8788 by default. Both use the same temporary EVM with different databases. Restarting discards the entire session.

Read `GET /health` for `demoOwner`. Fetch `GET /history?owner=ADDRESS&agentId=release-partners` from the publisher to see three real local version transactions and a single receipt. Send the receipt to the reader with `POST /verify`. To create fresh previews, reuse the second meeting's extraction ID from v2 and request version 2 or 3. Use a new agent ID to repeat everything from scratch. `Ctrl+C` stops the services.

## Rehearse end to end

| Command | Source | Execution |
| --- | --- | --- |
| `npm run demo` | Explicit sample extraction | Two isolated HTTP servers, independent databases and a disposable Anvil chain |
| `npm run demo -- --model` | Configured model | Same checks using real inference on the fictional meetings |
| `npm run demo:offline` | Local llama.cpp model | Runs inference over loopback, then stops the local processes |
| `npm run dev:offline` | Local llama.cpp model | Keeps a local API available for the browser, with both engines |

For offline inference, set `LLAMA_SERVER_PATH` to a [llama.cpp server executable](https://github.com/ggml-org/llama.cpp/releases) and `LOCAL_MODEL_FILE` to a GGUF file. The tested setup uses [Qwen2.5 1.5B Instruct Q4_K_M](https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF) and llama.cpp b13171. The small-model path processes one statement per utterance. It binds each result to that line and cannot resolve references to earlier speakers. Check the proposed rules before accepting them.

The rehearsal stores two encrypted versions, one deliberately altered and re-encrypted copy, an approval receipt and a report under `.local/rehearsal-model/` or `.local/rehearsal-sample/`. These examples use public fictional data. The ephemeral chain stops after the run. A later run creates new addresses and hashes. Use a persistent configured registry for network evidence.

## Real inputs

Copy `.env.example` to `.env` if missing. The process can instead load an explicit file using `MEMO_ENV`. Set `MODEL_BASE_URL` to an OpenAI-compatible base including the API prefix such as `http://localhost:11434/v1`, `MODEL_NAME` and optionally `MODEL_API_KEY`. Restart after changes. Only `engine: "model"` sends the supplied meeting to the configured chat completions endpoint. Model failures never switch to fixtures. Candidate memories are suggestions until confirmed by the user.

For a persistent deployment, follow the [registry setup](../../contracts/README.md), then run `npm start`. An actual wallet sends prepared transactions on your configured network. The running service checks the chain and runtime code. `/dev/send` is absent there. SQLite stores local drafts and original utterances in plaintext under `.local/`. Use a trusted single-user device, not a public multi-user deployment. The wallet address selects a local workspace and is not a login credential.
