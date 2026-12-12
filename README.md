# MemoAnchor

A meeting agent for project leads who need to share a public update without exposing internal names. A previously approved rule may go missing when memories are reorganized. MemoAnchor links each decision to the original utterance and checks whether the preview still uses the latest approved memory.

The demo uses two fictional meetings. The organizer restores one missing rule, keeps a newer grouping preference and changes the public name from **Northstar** to **Autumn Release**. A contract on an EVM network checks the current version before accepting an approval. Meeting text stays off chain.

## Try the agent

Use Node.js 24.12 or later. Start in a fresh checkout.

```bash
cd apps/api
npm ci
npm run sample:review
npm run me:proof
npm run me:sample
```

The first command after installation opens a recorded local run from two fictional meetings, checks the encrypted archives and verifies the approved and delivered copies. The second checks the real deployment and an isolated signed anchor on ME Hub. The last command replays the same five commitments from the local run against the deployed contract using a free, read-only call. No wallet or model configuration is required. Only the last two checks need network access after installation.

**Start here** · [Project brief](docs/SUBMISSION.md) · [Try five verification inputs](fixtures/review/README.md) · [Run a new meeting](apps/api/README.md#record-a-signed-meeting-on-me)

| Goal | Next step |
| --- | --- |
| Start two fresh local services, publish and retry | `npm run demo` uses explicitly labelled sample extraction and an ephemeral EVM |
| Try an independent reader with public samples | `npm run sample:reader` serves five examples on port 8788 |
| Keep a populated API running for the browser | `npm run showcase` in `apps/api`, then read [the integration guide](fixtures/README.md) |
| Use a real language model | Configure a compatible endpoint for `npm run demo -- --model`, or run [offline inference](apps/api/README.md) |
| Verify our two signed ME transactions | Run `npm run me:proof` in `apps/api`. No wallet or local configuration is required. |
| Check the meeting policy on ME | Use [the shared registry](contracts/README.md#shared-me-testnet-registry) and run `npm run me:simulate -- --deployed` |
| Connect your own wallet | Use the existing address, or [deploy a separate registry](contracts/README.md#target-an-me-network) |
| Rehearse a walkthrough | Use the [four-minute demonstration guide](docs/DEMO.md) |

## What the proof means

```mermaid
flowchart LR
    Words["Meeting transcript"] --> Rule["Human-approved rules"]
    Rule --> V2["v2 / missing name rule"]
    V2 --> V3["v3 / restore name, keep grouping"]
    V2 --> Old["Old preview"]
    V3 --> Current["Current preview"]
    Old --> Check{"Does the version and root match?"}
    Current --> Check
    Check -->|No| Halt["Rebuild before signing"]
    Check -->|Yes| Signed["Wallet approval"]
    Signed --> Box["Local inbox"]
    Box --> Compare["Compare both copies to the approved digest"]
```

A valid archive can be out of date. It can also contain a mistaken decision. The registry establishes the signing address, version order and approved digest. The organizer checks the meaning against the original words. A separate reader recomputes the evidence using its own RPC connection and a known contract address.

## ME testnet evidence

MemoryRegistry is deployed at `0x2299fF43385cA29AAdd2c5C588a12B0528756Fa9` on ME Hub testnet, EVM chain 400. Each wallet has its own version history and can use the same contract. The deploying account has no special privileges.

| Evidence | Result | Inspect |
| --- | --- | --- |
| Signed contract creation | Block 5802982. Runtime matches our Solidity build. | [Hub receipt](https://beta-hub-1317.explorer-testnet.me/cosmos/tx/v1beta1/txs/F540CF630F87C8F8FC092DB0348828A78FFB3E3431274330C5E93E870B24969B) |
| Signed connectivity check | Block 5802985. The emitted version-1 root matches a fresh contract read. | [Hub receipt](https://beta-hub-1317.explorer-testnet.me/cosmos/tx/v1beta1/txs/F6CD44DA594F640C5FB8198D66684B243E2134CA8C323080E10881E9ACAA2973) · [EVM hashes](contracts/evidence/me-testnet-deployment.json) |
| Read-only meeting rehearsal | Block 5803011. The deployed contract rejects stale v2, a substituted root and a replay. It accepts the correct v3 approval during the call. | [Call result](contracts/evidence/me-deployed-simulation.json) |
| Replay of the included model run | Block 5803404. All three roots and both digests come from [the portable checkpoint](fixtures/review/README.md). | [Input hashes, result and block](contracts/evidence/me-sample-simulation.json) |

The two signed transactions establish that the registry is live. The meeting rehearsal uses `eth_call`, which discards its state. A persistent meeting approval needs the organizer's own signature. The local demo uses disposable Anvil accounts.

## Development

Use Node.js 24 and npm. Install dependencies independently in each application. The API listens on `http://127.0.0.1:8787` during local development.

| Directory | Responsibility |
| --- | --- |
| `apps/api/` | Local agent, SQLite, wallet transaction preparation and proof verification |
| `contracts/` | Solidity registry for version roots and publication approvals |
| `packages/schema/` | TypeScript wire types shared with the browser |
| `fixtures/` | Synthetic meetings and integration examples |
| `apps/web/` | Browser application, maintained by the frontend teammate |

Create feature branches from `main`. Keep wallet keys in the signing application. Keep model credentials in an ignored local configuration file. The demonstration inbox is local to the publishing service.
