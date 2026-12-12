# Registry and wallet integration

Compile from `apps/api` using `npm ci` and `npm run contract:build`. The artifact contains the ABI, deployment bytecode and expected runtime hash. Solidity 0.8.30 targets Paris for compatibility. The constructor takes no arguments. Each wallet has an independent history per `keccak256(UTF-8(agentId))`.

- `append` accepts the expected parent version and a nonzero 32-byte memory root. A second writer with the old parent must reconcile first.
- `approve` accepts the current version, its root, a fresh operation ID and a salted digest of the exact public copy. An approval event is evidence of the wallet's action at that block. It does not establish delivery or the truth of a meeting statement.
- `head`, `rootAt` and `used` are read-only. The registry holds no plaintext, receives no tokens and has no privileged writer.

## Shared ME testnet registry

Use the live registry for new wallet histories. There is no need to deploy a copy for each user.

| Field | Value |
| --- | --- |
| Hub / EVM | `mechain_400-1` / `400` (`0x190`) |
| MemoryRegistry | `0x2299fF43385cA29AAdd2c5C588a12B0528756Fa9` |
| Creation transaction | `0xb9b16af068d7f4d939cdd8f57336cda13f13b869358934ffb0508c0adf77600a` |
| First anchor | `0x6cb61330d2c2cd70fed1aab9493d9ef98a11c70389cf2f656009c14126665ab6` |
| Version 1 root | `0xf831ebe51642d46b498a76587617d1514430f6b1ae6c1ceb3a24433adf787470` |

From `apps/api`, run `npm ci` once and then `npm run me:proof`. The verifier recomputes the synthetic commitment from deployment data. It checks sender, creation bytecode, runtime hash, calldata, event, stored root and both Hub receipts. Each Hub transaction has its own hash and includes the EVM hash as an event attribute. The [public proof](evidence/me-testnet-deployment.json) records both pairs. Verification requires a reachable ME node and no wallet.

The first signed anchor is a connectivity check under an isolated test address. That address signed only two fixed zero-value transactions. Its key was discarded. It has no privileged role in the contract.

## Signed meeting on ME

A different organizer signed three revisions and one approval for `release-partners` on the shared registry. Run `npm run me:review` from `apps/api`. The verifier opens the archives in a fresh database, checks the [four signed transactions](../fixtures/review/me/transactions.json) and compares the [same approval request](../fixtures/review/me/window.json) on either side of the correction. The wallet, operation ID, root and digest stay fixed. At block 5805484 version 2 is current. At 5805486 version 3 is current and the call returns `StaleVersion(2, 3)`. See [the reproduction guide](../fixtures/review/me/README.md).

## Additional policy simulation

Copy the public ME fields from [the example environment](../apps/api/.env.example) to the local `.env`. Run `npm run me:simulate -- --deployed 5803011` to reproduce the [recorded meeting rehearsal](evidence/me-deployed-simulation.json) on a node retaining the block. Omit the height for current state. [LiveRehearsal](LiveRehearsal.sol) calls the existing registry and checks an obsolete preview, a substituted root, a correct approval and a repeat. The caller has no history outside the simulation. Use `--deployed --from-model` after `npm run demo:offline` for new local-model commitments.

## Read-only network rehearsal

Run `npm run me:simulate` with `ME_RPC_URL` and `ME_CHAIN_ID`. The command compiles a constructor that creates the same registry inside one `eth_call`. It appends three synthetic roots, checks the old root, records the rejection of a v2 approval after v3 and approves v3. It compares the simulated runtime with the pinned artifact.

[Captured result for ME testnet block 5802508](evidence/me-testnet-call.json) records the block hash, code and input hashes, decoded result and returned bytes. The [three roots and two digests](evidence/demo-values.json) came from the public fictional meetings processed by an offline Qwen model. The simulated caller is the helper contract. This is a test of version enforcement, with no persistent deployment, wallet signature or transaction hash.

On an endpoint retaining that state, `npm run me:simulate -- 5802508` repeats the captured call. Otherwise run at the latest block. To simulate your own new synthetic run, run `npm run demo:offline` then `npm run me:simulate -- --from-model`. This sends only the public probe bytecode and the five commitments. Fresh salts and a new disposable wallet change the input hashes.

## Target an ME network

Copy `.env.example` to `.env` in `apps/api`. Confirm the accepted network with the organizer. The [official SDK configuration](https://github.com/openmetaearth/meta-earth-js-sdk/blob/master/src/config/define.ts) lists a test endpoint at `http://118.175.0.249:8545` (EVM chain 400) and a Hub REST endpoint at `http://118.175.0.249:1317`. These are HTTP endpoints for public test data. Prefer an authenticated HTTPS transport for real workloads. The [faucet](https://www.mec.me/en-US/faucet) provides test resources.

Run `npm run me:check -- 0xYOUR_ADDRESS` first. The EVM signing account must be available in your wallet. Re-encoding a Cosmos address does not establish this. ME ID association uses the [SDK's main and sub-account routes](https://github.com/openmetaearth/meta-earth-js-sdk/blob/master/src/api/identity.ts). It is separate from a signature and from team eligibility.

For a separate deployment, use an empty `ME_REGISTRY` in a separate local config. Run `npm run me:deploy -- 0xYOUR_ADDRESS` to estimate gas and write an unsigned deployment descriptor under `.local/`. In the signing application, check the chain and account, then request the descriptor's `method` and `params` through the connected provider. The wallet must confirm. Set `ME_REGISTRY` to the resulting contract address and run `npm run me:check` again. It compares the on-chain runtime bytecode with the pinned artifact.

An optional deployment tool, `npm run me:wallet -- 0xYOUR_ADDRESS`, serves a loopback page for an EIP-1193 wallet on the same computer. Check the account and network in the wallet. Confirm each request there. The page can resume from public EVM hashes. A phone wallet will not connect automatically.

The one-time deployment path used for this shared example is available as `npm run me:bootstrap`. It creates a test-only address and a fixed pair under ignored `.local/`. The key is never saved. Only use faucet tokens and only if a separate test deployment is actually needed. Unused tokens cannot be recovered. `npm run me:bootstrap -- --submit` submits the pair after funding and verifies both receipts. It never asks for an existing wallet key. Keep the pair locally until verified. Re-running uses the same two hashes.

## First signed write

1. Run `npm run me:probe -- 0xOWNER DEPLOYMENT_HASH` to check the sender, creation code and deployed runtime. It writes a deterministic request for an isolated connectivity agent. Keep this request until it is confirmed.
2. After checking the network and fees, send the saved request's method and params through the wallet. The API never asks for signing keys. Record the hash.
3. Run `npm run me:probe -- 0xOWNER DEPLOYMENT_HASH WRITE_HASH`. This verifies the exact sender, destination, calldata, event and root read-back. Keep the resulting local evidence JSON for the English submission.

The application returns a prepared transaction for each version and approval. Confirm only after inspecting the summary and the wallet request. Record the chain ID, contract, deployment hash and successful write receipts separately from local test evidence.
