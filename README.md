# MemoAnchor

A meeting agent for project leads who need to share a public update without exposing internal names. A previously approved rule may go missing when memories are reorganized. MemoAnchor links each decision to the original utterance and checks whether the preview still uses the latest approved memory.

The demo uses two fictional meetings. The organizer restores one missing rule, keeps a newer grouping preference and changes the public name from **Northstar** to **Autumn Release**. A contract on an EVM network checks the current version before accepting an approval. Meeting text stays off chain.

[Cross-meeting notes and frontend quickstart](docs/MEETING-NOTES.zh-CN.md) · [Five synthetic meeting responses](fixtures/notes/meetings.json)

## Verify the meeting

[Inspect the signed v3 approval on ME Hub testnet](https://beta-hub-26657.explorer-testnet.me/tx?hash=0x7BD296CB0A3B542EA62810E11127CAA69CEE2FCFA3AEAFF4761127910D737609) · [Compare the same call at two blocks](fixtures/review/me/README.md) · [Read the project brief](docs/SUBMISSION.md)

Start in a fresh checkout with Node.js 24.12 or later.

```bash
cd apps/api
npm ci
npm run me:review
npm run me:proof
```

The first check verifies three signed versions and a signed approval. It runs the same v2 approval as a read-only call at **5805484** and **5805486**. The call succeeds before the correction and returns `StaleVersion(2, 3)` after it. The old root is still valid. An independent reader also detects an edited source and a changed delivery. The second check covers the separate contract deployment and connectivity anchor.

The ME checks need network access. If a node has pruned historical state, `npm run me:review -- --latest` verifies the signed history and current rejection without replaying the two blocks. No wallet, model or configuration file is required. Use `npm run sample:review` after installation for a separate local Anvil recording.

| Goal | Next step |
| --- | --- |
| Start two fresh local services, publish and retry | `npm run demo` uses explicitly labelled sample extraction and an ephemeral EVM |
| Open the signed meeting in a read-only service | `npm run me:reader` serves [five verification inputs](fixtures/review/me/README.md) on loopback port 8788 |
| Keep a populated API running for the browser | `npm run showcase` in `apps/api`, then read [the integration guide](fixtures/README.md) |
| Compare an AI proposal with an independent review | [Configure two chat routes](apps/api/README.md#independent-meeting-review) and use the extraction and review jobs with a custom meeting. |
| Use a real language model | Configure a compatible endpoint for `npm run demo -- --model`, or run [offline inference](apps/api/README.md) |
| Record a new meeting under a different wallet or agent ID | [Organizer instructions](apps/api/README.md#record-a-signed-meeting-on-me) |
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
    Old --> Check{"Do the version and root match?"}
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
| Signed meeting revisions | Blocks 5805482, 5805484 and 5805486. The same organizer restores one preference while keeping the newer grouping rule. | [v1](https://beta-hub-26657.explorer-testnet.me/tx?hash=0xDAF257D39BF1891E01ED1EC4675DA523534308930D2420331F74DB0E25DFF3BB) · [v2](https://beta-hub-26657.explorer-testnet.me/tx?hash=0x605F55687C529E7205689A5CCCB5FF5E2E1FBDDDE92A538720F5AA9152D67D28) · [v3](https://beta-hub-26657.explorer-testnet.me/tx?hash=0x0893AC9D811458EC6550E144C949DB9FC2A0CB56AAFF0C4AE54028E149E63F99) |
| Signed v3 publication approval | Block 5805490. A fresh reader checks the event and both copies of the update. | [Hub receipt](https://beta-hub-26657.explorer-testnet.me/tx?hash=0x7BD296CB0A3B542EA62810E11127CAA69CEE2FCFA3AEAFF4761127910D737609) · [Published copy](fixtures/review/me/receipt.json) |
| Two read-only checks of the v2 request | The only changed input is the target block. Neither call persisted an approval. | [Request and raw results](fixtures/review/me/window.json) |

The four signed meeting writes cost a combined 0.0004 test MEC after refunds. [EVM and Hub transaction IDs](fixtures/review/me/transactions.json) identify the same writes in the two interfaces. The organizer used a dedicated test wallet. The ME contract records approvals. Delivery is recorded in the application's local inbox.

The [Anvil checkpoint](fixtures/review/README.md#restore-the-local-checkpoint) has its own wallet and chain. An optional [ME simulation at block 5803404](contracts/evidence/me-sample-simulation.json) uses commitments from that separate local recording.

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
