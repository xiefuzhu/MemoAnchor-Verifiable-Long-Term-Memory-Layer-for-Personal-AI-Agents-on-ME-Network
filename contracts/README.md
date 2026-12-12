# Registry and wallet integration

Compile from `apps/api` using `npm ci` and `npm run contract:build`. The artifact contains the ABI, deployment bytecode and expected runtime hash. Solidity 0.8.30 targets Paris for compatibility. The constructor takes no arguments. Each wallet has an independent history per `keccak256(UTF-8(agentId))`.

- `append` accepts the expected parent version and a nonzero 32-byte memory root. A second writer with the old parent must reconcile first.
- `approve` accepts the current version, its root, a fresh operation ID and a salted digest of the exact public copy. An approval event is evidence of the wallet's action at that block. It does not establish delivery or the truth of a meeting statement.
- `head`, `rootAt` and `used` are read-only. The registry holds no plaintext, receives no tokens and has no privileged writer.

## Read-only network rehearsal

Run `npm run me:simulate` with `ME_RPC_URL` and `ME_CHAIN_ID`. The command compiles a constructor that creates the same registry inside one `eth_call`. It appends three synthetic roots, checks the old root, records the rejection of a v2 approval after v3 and approves v3. It compares the simulated runtime with the pinned artifact.

[Captured result for ME testnet block 5802508](evidence/me-testnet-call.json) records the block hash, code and input hashes, decoded result and returned bytes. The [three roots and two digests](evidence/demo-values.json) came from the public fictional meetings processed by an offline Qwen model. The simulated caller is the helper contract. This is a test of version enforcement, with no persistent deployment, wallet signature or transaction hash.

On an endpoint retaining that state, `npm run me:simulate -- 5802508` repeats the captured call. Otherwise run at the latest block. To simulate your own new synthetic run, run `npm run demo:offline` then `npm run me:simulate -- --from-model`. This sends only the public probe bytecode and the five commitments. Fresh salts and a new disposable wallet change the input hashes.

## Target an ME network

Copy `.env.example` to `.env` in `apps/api`. Confirm the accepted network with the organizer. The [official SDK configuration](https://github.com/openmetaearth/meta-earth-js-sdk/blob/master/src/config/define.ts) lists a test endpoint at `http://118.175.0.249:8545` (EVM chain 400) and a Hub REST endpoint at `http://118.175.0.249:1317`. These are HTTP endpoints for public test data. Prefer an authenticated HTTPS transport for real workloads. The [faucet](https://www.mec.me/en-US/faucet) provides test resources.

Run `npm run me:check -- 0xYOUR_ADDRESS` first. The EVM signing account must be available in your wallet. Re-encoding a Cosmos address does not establish this. ME ID association uses the [SDK's main and sub-account routes](https://github.com/openmetaearth/meta-earth-js-sdk/blob/master/src/api/identity.ts). It is separate from a signature and from team eligibility.

Run `npm run me:deploy -- 0xYOUR_ADDRESS` to estimate gas and write an unsigned deployment descriptor under `.local/`. In the signing application, check the chain and account, then request the descriptor's `method` and `params` through the connected provider. The wallet must confirm. Set `ME_REGISTRY` to the resulting contract address and run `npm run me:check` again. It compares the on-chain runtime bytecode with the pinned artifact.

## First signed write

1. Run `npm run me:probe -- 0xOWNER DEPLOYMENT_HASH` to check the sender, creation code and deployed runtime. It writes a request for a fresh connectivity agent, separate from the meeting demo. Keep this request until it is confirmed.
2. After checking the network and fees, send the saved request's method and params through the wallet. The API never asks for signing keys. Record the hash.
3. Run `npm run me:probe -- 0xOWNER DEPLOYMENT_HASH WRITE_HASH`. This verifies the exact sender, destination, calldata, event and root read-back. Keep the resulting local evidence JSON for the English submission.

The application returns a prepared transaction for each version and approval. Confirm only after inspecting the summary and the wallet request. Record the chain ID, contract, deployment hash and successful write receipts separately from local test evidence.
