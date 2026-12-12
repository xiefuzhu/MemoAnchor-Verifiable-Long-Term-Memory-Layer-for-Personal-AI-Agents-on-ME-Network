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

[Open the signed approval](https://beta-hub-26657.explorer-testnet.me/tx?hash=0x7BD296CB0A3B542EA62810E11127CAA69CEE2FCFA3AEAFF4761127910D737609) · [Inspect all four meeting transactions](../fixtures/review/me/README.md) · [Compare the same call at two heights](../fixtures/review/me/window.json)

Use Node.js 24.12+ and npm. In a clean checkout at the supplied commit, run these commands. The verification process requires a reachable ME Hub testnet node retaining the recorded state. No wallet, model or credentials are needed.

```bash
cd apps/api
npm ci
npm run me:review
npm run me:proof
```

| What to look for | Evidence |
| --- | --- |
| Four signed meeting transactions | One organizer recorded [v1](https://beta-hub-26657.explorer-testnet.me/tx?hash=0xDAF257D39BF1891E01ED1EC4675DA523534308930D2420331F74DB0E25DFF3BB), [v2](https://beta-hub-26657.explorer-testnet.me/tx?hash=0x605F55687C529E7205689A5CCCB5FF5E2E1FBDDDE92A538720F5AA9152D67D28), [v3](https://beta-hub-26657.explorer-testnet.me/tx?hash=0x0893AC9D811458EC6550E144C949DB9FC2A0CB56AAFF0C4AE54028E149E63F99) and [publication approval](https://beta-hub-26657.explorer-testnet.me/tx?hash=0x7BD296CB0A3B542EA62810E11127CAA69CEE2FCFA3AEAFF4761127910D737609). The [EVM and Hub records](../fixtures/review/me/transactions.json) show total net fees of 0.0004 test MEC. |
| A successful v2 call followed by `StaleVersion(2, 3)` | The exact same request succeeded at block 5805484 and failed at 5805486. The original root was intact and the operation ID unused. These two `eth_call` checks did not write to the network. |
| `HISTORICAL`, `CURRENT` and `MISMATCH` | A fresh reader checks the [signed meeting samples](../fixtures/review/me/README.md#3-verify-the-copies-independently). The extraction used local Qwen2.5 1.5B Instruct through llama.cpp. The reader does not need access to the publisher's database. |
| `VERIFIED` followed by a delivery mismatch | The [exported receipt](../fixtures/review/me/receipt.json) matches the approval. [The edited copy](../fixtures/review/me/receipt-altered.json) changes one delivered quote. |
| Matching registry code and first root | The [deployment](https://beta-hub-26657.explorer-testnet.me/tx?hash=0xF540CF630F87C8F8FC092DB0348828A78FFB3E3431274330C5E93E870B24969B) and [connectivity check](https://beta-hub-26657.explorer-testnet.me/tx?hash=0xF6CD44DA594F640C5FB8198D66684B243E2134CA8C323080E10881E9ACAA2973) were signed separately. [The net cost](../contracts/evidence/me-testnet-deployment.json) was 0.000469 test MEC. |

Use `npm run me:reader` for a [hands-on check](../fixtures/review/README.md#try-a-different-input) on a second computer. For a separate local Anvil recording after installation, use `npm run sample:review`. To run a new model extraction and sign on ME, follow [the organizer workflow](../apps/api/README.md#record-a-signed-meeting-on-me).

If an RPC has pruned historical contract state, `npm run me:review -- --latest` checks the four signed transactions and current rejection. It reports that the historical comparison was skipped.

## How ME enforces the decision

The [Solidity registry](../contracts/MemoryRegistry.sol) at `0x2299fF43385cA29AAdd2c5C588a12B0528756Fa9` on ME Hub testnet, EVM chain 400, keeps independent histories by wallet and agent. Each write checks its expected parent. Each approval checks the latest version, the corresponding root and an unused wallet operation ID. The registry has no administrator. A fresh reader queries its own RPC endpoint and checks contract bytecode, signer, calldata, event and stored root.

A wallet signature establishes account control. The optional ME ID lookup reports address association separately. Meeting text stays off chain. The application stores the working copy in local SQLite. Exported backups use scrypt and AES-256-GCM. The sample password is intentionally public.

The organizer remains responsible for deciding whether the proposed memory is correct. The chain records approval. The demonstration inbox records local delivery. The agent does not send external emails.
