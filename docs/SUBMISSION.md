# MemoAnchor

**HARBOR 2026 · Track 4 · AI and Trust Infrastructure**

A project lead is about to send a partner update. The old draft is authentic. A more recent correction has made it unsafe. MemoAnchor gives an independent reader enough evidence to answer two different questions. Has the document changed? Can its memory version still authorize a new publication?

[Source repository](https://github.com/xiefuzhu/MemoAnchor-Verifiable-Long-Term-Memory-Layer-for-Personal-AI-Agents-on-ME-Network) · [Local execution](../apps/api/README.md) · [Evidence files](../fixtures/review/README.md) · [ME registry](../contracts/README.md#shared-me-testnet-registry)

## Who needs it

Teams that brief external partners often reuse rules across meetings. A project name, embargo or review requirement can disappear during a later edit. Regenerating a summary may hide the reason for the change. The organizer needs a way to correct one preference, preserve the newer work and invalidate a pending approval in another window.

## What a reviewer can try

1. **Trace the decision.** In [two fictional meetings](../fixtures/meetings.json), Ada asks the team to call Northstar “Autumn Release” outside the project. Each proposed rule and action points to an utterance. Ben has a Monday deadline. Lin has no agreed deadline.
2. **Recover a preference.** An explicitly labelled edit replay drops the naming rule and adds grouping by owner. Restore the name alone. The internal extraction stays fixed. Both the public draft and its citations now use Autumn Release.
3. **Test the older preview.** The v2 archive still matches its root. When v3 is current, the registry refuses a new v2 approval. An altered archive fails even after successful decryption.
4. **Check an approved copy.** Recompute the approved and delivered digests independently. Change a single delivered quote. The approval stays valid and the delivery fails verification.

## Run the evidence

Use Node.js 24.12+ and npm. In a clean checkout at the supplied commit, run the commands below. The review path needs no wallet, model key or configuration file.

```bash
cd apps/api
npm ci
npm run sample:review
npm run me:proof
npm run me:sample -- 5803404
```

| What to look for | Source and scope |
| --- | --- |
| `HISTORICAL`, `CURRENT` and `MISMATCH` | The [recorded local run](../fixtures/review/anvil/summary.json) used llama.cpp and Qwen2.5 1.5B Instruct. The reader restores the Anvil blocks and receipts, with no access to the original database. |
| Registry runtime and anchored root match | Two signed ME Hub testnet transactions cover [contract creation](https://beta-hub-26657.explorer-testnet.me/tx?hash=0xF540CF630F87C8F8FC092DB0348828A78FFB3E3431274330C5E93E870B24969B) and [an isolated first root](https://beta-hub-26657.explorer-testnet.me/tx?hash=0xF6CD44DA594F640C5FB8198D66684B243E2134CA8C323080E10881E9ACAA2973). Together they cost 0.000469 test MEC after Hub refunds. [EVM hashes, fees and block IDs](../contracts/evidence/me-testnet-deployment.json) |
| `StaleVersion(2, 3)` and successful v3 simulation | The [ME call at block 5803404](../contracts/evidence/me-sample-simulation.json) reused three roots and two digests from the local recording. The transient caller left no meeting state. Run `npm run me:sample` for a fresh call if the provider has pruned historical state. |
| `VERIFIED` followed by a delivery mismatch | The [recorded local receipt](../fixtures/review/anvil/receipt.json) matches its Anvil approval event. [The edited copy](../fixtures/review/anvil/receipt-altered.json) changes one quote. |

Use `npm run sample:reader` for a [hands-on check](../fixtures/review/README.md#try-a-different-input) on a second computer. Use `npm run demo` to create new local transactions with fixture extraction. To run a fresh model and sign on ME, follow [the organizer workflow](../apps/api/README.md#record-a-signed-meeting-on-me).

## How ME enforces the decision

The [Solidity registry](../contracts/MemoryRegistry.sol) at `0x2299fF43385cA29AAdd2c5C588a12B0528756Fa9` on ME Hub testnet, EVM chain 400, keeps independent histories by wallet and agent. Each write checks its expected parent. Each approval checks the latest version, the corresponding root and an unused wallet operation ID. The registry has no administrator. A fresh reader queries its own RPC endpoint and checks contract bytecode, signer, calldata, event and stored root.

A wallet signature establishes account control. The optional ME ID lookup reports address association separately. Meeting text stays off chain. The application stores the working copy in local SQLite. Exported backups use scrypt and AES-256-GCM. The sample password is intentionally public.

The organizer remains responsible for deciding whether the proposed memory is correct. The chain records approval. The demonstration inbox records local delivery. The agent does not send external emails.
