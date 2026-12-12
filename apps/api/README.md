# Local API

Run the following in `apps/api` with Node.js 24.12+.

```bash
npm ci
npm run dev
```

The disposable mode starts a private loopback Anvil process, deploys the registry and starts the API at `http://127.0.0.1:8787`. No wallet extension or API token is needed to replay the fixtures. Local chain state and the demonstration database last for the current session. Use the `demoOwner` value from `GET /health`. A restart creates a new wallet and chain.

See [frontend handoff](../../fixtures/README.md) and [wire types](../../packages/schema/index.ts). The default browser origin is `http://localhost:5173` or `http://127.0.0.1:5173`. Override with `WEB_ORIGIN` if needed.

## One-step meetings and notes

See [the frontend guide and offline examples](../../docs/MEETING-NOTES.zh-CN.md) and the [browser client](../../packages/meeting-client/index.ts). With both models running on local Magpie, use `npm run dev:magpie` to start a disposable demo. On a persistent ME publisher set both model routes below and use `npm start`.

`POST /meetings/jobs` accepts `{ owner, agentId, meeting, audience? }`. Poll `GET /meetings/jobs?jobId=…`. Success includes the reviewed `result` and `notes` with saved changes, pending items and open reminders. A failed review can resume from its proposal via `POST /meetings/jobs/retry`. This path sends the transcript and active note index to the configured models, with selected topic pages sent only to the reviewer. Use authorized inputs. Separate extract and review jobs do not maintain this notebook.

Local notes are editable before signing. Use `GET /notes` for the live index, `GET /note` for Markdown and source history, `POST /notes` to save corrections and `POST /notes/undo` to reverse the latest edit. An explicit `POST /notes/anchor` or `includeNotes: true` on a preference revision prepares a batch for the existing signature and confirmation flow. Only signed versions enter the encrypted backup. `npm run notes:export -- meetings` exports a private plaintext copy to `.local`. Set `MEMO_OWNER` for a persistent publisher.

## Long meetings

The publisher accepts `POST /extract/jobs` with the same `{ meeting, engine }` as `POST /extract`. The synchronous endpoint still returns an extraction directly. Jobs let a browser resume after a page reload or HTTP disconnect. A duplicate submission to the same publisher with the same model configuration and input reuses its job. Treat the job ID as local to that database.

| Request | Result |
| --- | --- |
| `POST /extract/jobs` | HTTP 202 while running, otherwise the saved result. Keep `jobId`. |
| `GET /extract/jobs?jobId=…` | `running`, `succeeded` with `extractionId`, or `failed` with `error.code`. Fetch the full result from `GET /extraction?extractionId=…`. |
| `POST /extract/jobs/retry` with `{jobId}` | Reuses the saved input after failure. Returns the current state if already running or complete. |

`MODEL_TIMEOUT_MS` defaults to 240000 per model request. The job reports the configured timeout and its start time. Local llama mode makes a request per line. The synchronous endpoint distinguishes `MODEL_TIMEOUT` (504) from invalid content (`MODEL_RESPONSE`), invalid references (`INVALID_EXTRACTION`), transport failure (`MODEL_NETWORK`) and upstream HTTP errors (`MODEL_HTTP`). A failed job reports the corresponding code in its state.

In the persistent publisher, a restart leaves a running job as `EXTRACTION_INTERRUPTED` for explicit retry. Failed jobs retain the meeting locally. After success only the extraction retains the input. The disposable demo loses its database at exit. The configured model receives the entire meeting, including any private lines. Only send transcripts authorized for that service.

If the first extraction response contains malformed JSON, the publisher requests JSON mode once within the same time budget. No syntax repair is applied to the text. Multiple owners in an array are joined with ` & ` for compatibility. Unsupported alias suggestions produce `candidateIssues` instead of discarding the valid tasks and decisions.

For an action with several sources, show all `sourceLineIds` in transcript order. A short acceptance may be the primary line even when a separate speaker introduced the task and a later line supplied its due date.

## Independent meeting review

The optional reviewer runs in its own chat on the configured gateway. Both model routes receive the transcript, **including private lines**. If an active scope is supplied they also get the applicable preference values. The reviewer also sees the proposal and, for a saved version, the actual draft including any author edit. It has no tools or signing authority. Use only material authorized for both services.

```bash
# Example for a Magpie gateway on the publisher machine, from apps/api
MODEL_BASE_URL=http://127.0.0.1:3425/v1 MODEL_NAME=zhipu/glm-5.3-flash \
REVIEW_MODEL_NAME=zhipu/glm-5.4 MODEL_THINKING=disabled npm run showcase
```

`MODEL_THINKING=disabled` requests an optional provider-specific setting. Leave it blank on gateways that do not support it. The preset showcase still uses fixtures. Submit a custom meeting with `engine: "model"` to run inference. A publisher advertises the configured reviewer as `GET /health` → `reviewModel`. Omitting `REVIEW_MODEL_NAME` keeps single-model operation. The fixture, local llama and read-only paths need no reviewer.

1. Read `GET /history` for your owner and agent. Use the active head, including 0 for a new scope. The publisher checks the current root against the registry and its local snapshot before supplying any saved preferences.
2. Submit `POST /extract/jobs` with `{ meeting, engine: "model", context: { owner, agentId, version, audience } }`. Context is optional for a standalone initial extraction. Fetch the successful extraction for the author's first view. Retain its original ID.
3. Submit `POST /review/jobs` with `{ owner, agentId, version, audience, extractionId, edit? }` using that original ID. Poll `GET /review/jobs?jobId=…`. Use `POST /review/jobs/retry` with `{jobId}` after failure. These routes have the same states as extraction jobs. A repeat on the same publisher and input returns the saved result. A review never calls the first model again.
4. Fetch the **second** extraction. It holds the revised data plus `review.proposalId`, the model, scope, root, issues and status. Compare it to the first. `pass` means no issue reported, `revised` shows proposed changes and `needs_review` calls for a human decision. Use `review.issues[].lineIds` for the original evidence. Unknown source IDs or non-verbatim spans cause `INVALID_REVIEW`. Never present a failed job as a pass.
5. Use the reviewed ID when adopting rules. Pending candidates do not apply to a draft. Version 0 supports reviewing candidates only. Once the user signs a change, request a fresh review against the new version using the **original** ID. A different audience, body or citation selection also needs a fresh review. Supply the same `edit` object to review and preview.
6. `POST /preview` returns the actual recipient draft. When `needsDecision` is true the owner can revise and review again, or explicitly accept the proposed result by requesting a fresh preview with `reviewDecision: "accept"`. For a disputed masking change, `review.relaxed` lists earlier proposed restrictions. The owner can instead send `reviewDecision: "keep_private"` to retain them. Author-marked private lines are excluded in both cases. For memory adoption the owner's explicit confirmation is `change.acceptReview: true`. Never set this automatically. The owner's existing wallet confirmation remains necessary.

For a reviewed publication, `review.publicCitationIds` selects a minimal set of evidence. The published fragments are limited to the intersection of this selection, the author's chosen sources (or the generated sources), and what remains after privacy filtering. A missing selection from the reviewer defaults to no public quotes. The full `sourceLineIds` stay available internally. Always display `preview.draft` exactly as returned and check its evidence before approving.

For a one-copy exception supply `edit.exceptNameFrom` with a single active internal alias and use the same edit in review and preview. The owner must explicitly confirm this choice before any approval. It never edits the version's rules. When the reviewed proposal changes, `review.proposalDraft` can show the earlier draft for comparison. Treat it as private.

`REVIEW_REQUIRED` means the initial ID was supplied where a reviewed ID is required. `REVIEW_OUTDATED` means the reviewed context changed. `REVIEW_DECISION` means an unresolved question still awaits the author. `STALE_VERSION` requires a refreshed head. `JOB_CHANGED` means the configuration or root has changed since a failed attempt. Submit a new request with the current context.

The model proposes source spans and exceptions. The publisher verifies literal support, excludes marked private lines and identified terms, and constructs the outgoing quotes from source fragments. This cannot detect every paraphrase, ambiguous instruction or omitted secret. Read the complete draft before signing. `review`, `internal`, `disclosure` and raw transcripts remain on the author side. The receipt binds the reviewed extraction ID and final draft without revealing the review text. An encrypted memory backup includes the evidence for each adopted version. It does not copy every draft stored on the authoring device. No additional transaction is required for the review itself.

## Use the deployed ME testnet registry

In a fresh checkout, run `npm ci` once. The [signed meeting](../../fixtures/review/me/README.md) requires no wallet, model or local settings to verify. The testnet node must retain the recorded execution state.

| Command | Result |
| --- | --- |
| `npm run me:review` | Verify three version transactions, the approval and both copies. Reissue the same v2 request before and after the correction without broadcasting. |
| `npm run me:proof` | Verify deployment and the isolated first anchor. |
| `npm run me:reader` | Verify the signed meeting, then keep the read-only service open on `127.0.0.1:8788`. Use `/review/summary.json` for the owner, agent and extraction. See [sample requests](../../fixtures/review/README.md#try-a-different-input). |

To start a new publishing session, copy `.env.example` to `.env` if missing. The example contains the shared testnet address. For an existing setup, copy only the public ME fields. Check the target with `npm run me:check`.

- `npm start` starts the persistent ME API. Set the model fields for chat-completion inference or use the synthetic fixture engine.
- `npm run start:offline` runs local llama.cpp inference with the persistent ME registry. The model stays local. Contract reads still need network access.
- `npm run me:simulate -- --deployed` checks the three-version policy against the deployed registry without sending transactions.

The browser must use its connected wallet for each real write. The temporary deployer cannot sign another transaction. The ME service exposes no `/dev/send` endpoint.

## Record a signed meeting on ME

Use the testnet only. The [official faucet](https://www.mec.me/en-US/faucet) supplies test funds for gas. Choose the Hub destination. Use a separate wallet with EVM signing support and verify it controls the account you fund. Keep all private keys and recovery phrases in the wallet.

1. Set the public ME fields from [the example](.env.example) and configure either a chat endpoint or the local model paths. Run `npm run me:check -- YOUR_PUBLIC_ADDRESS`. A public address can use either `me1…` or `0x…` format. A reported ME ID association and signing control are separate facts.
2. Run `npm run start:offline` for llama.cpp or `npm start` for a chat endpoint. Leave it running. The local server stores the transcript and draft history in SQLite. The reader on another device needs only public network settings.
3. In a second terminal, run `npm run me:meeting -- YOUR_PUBLIC_ADDRESS release-partners`. Use a fresh agent ID for a new run. This command extracts both fictional transcripts once, prints the current step and saves a wallet descriptor under `.local/meetings/`. It never signs.
4. Review the draft, requested chain, account, contract and fee. In a connected EVM wallet, use the returned `eth_sendTransaction` request through the application. The request's `params[0]` contains the exact transaction. Each request transfers zero MEC. The wallet pays testnet gas. Never sign a descriptor copied from another run.
5. Run `npm run me:meeting -- YOUR_PUBLIC_ADDRESS release-partners EVM_TRANSACTION_HASH` with the returned hash. Repeat for each step. The four writes are v1, the v2 edit replay, v3 and final approval. Before step four the script reissues the old approval as an `eth_call`, records `StaleVersion(2, 3)` and displays the new public draft. Review both the body and citations before approving.
6. After confirmation, use the printed public evidence directory with `node scripts/review.ts --me --dir "DIRECTORY" --save-hub`. Copy only the fictional evidence files to a clean reader. There, run `node scripts/review.ts --me --dir "DIRECTORY" --serve`. This checks the ME receipts and issues the same call at the v2 block and at the recorded rejection block.

If cancelled, repeat step 3 with the same account and project. If a transaction was sent, supply its hash again until confirmed. Keep the original SQLite database and local session together. Use a different agent ID for another recording. The public sample password is `public-demo-only`. Keep real transcripts and passwords out of this demo workflow.

In environments that require an HTTPS proxy, Node 24 can use the existing proxy settings with `NODE_USE_ENV_PROXY=1`. Include localhost and 127.0.0.1 in `NO_PROXY` when using local inference. On an RPC failure the UI should preserve the draft and display a pending verification state.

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
