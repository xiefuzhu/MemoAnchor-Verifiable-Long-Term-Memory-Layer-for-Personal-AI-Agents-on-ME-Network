# MemoAnchor

A meeting agent for project leads who need to share a public update without exposing internal names. A previously approved rule may go missing when memories are reorganized. MemoAnchor links each decision to the original utterance and checks whether the preview still uses the latest approved memory.

The demo uses two fictional meetings. The organizer restores one missing rule, keeps a newer grouping preference and changes the public name from **Northstar** to **Autumn Release**. A contract on an EVM network checks the current version before accepting an approval. Meeting text stays off chain.

## Try the agent

Use Node.js 24.12 or later. In a fresh checkout:

```bash
cd apps/api
npm ci
npm run demo
```

This runs the two fictional meetings against a real local EVM with sample extraction. Two isolated HTTP services verify the current and historical archives. A stale call fails. A fresh approval produces one receipt even if the client retries. The script also changes a delivered citation and verifies that it no longer matches.

| Goal | Next step |
| --- | --- |
| Keep a populated API running for the browser | `npm run showcase` in `apps/api`, then read [the integration guide](fixtures/README.md) |
| Use a real language model | Configure a compatible endpoint for `npm run demo -- --model`, or run [offline inference](apps/api/README.md) |
| Reproduce a read-only call on ME | [Configure the RPC](contracts/README.md) and run `npm run me:simulate` |
| Deploy with a wallet | Follow [deployment and first write](contracts/README.md#first-signed-write) |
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

The [recorded ME testnet run](contracts/evidence/me-testnet-call.json) is a read-only simulation of the registry. Local Anvil transactions are disposable. A persistent ME deployment requires a funded signing account on the intended network. Do not present simulated calls as signed transactions.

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
