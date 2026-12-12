# Browser handoff

Use `flow.json` for offline screen design. Its addresses, hashes and transaction data are illustrative. **Never send these values to a wallet.** The shared request and response types live in [packages/schema](../packages/schema/index.ts). Only import types, no API dependencies. Use independent browser and server lockfiles.

## Suggested UI sequence

1. Import `meetings.json` and `flow.json` in the browser. Show `extractions[0]` and jump from each `lineId` to the original utterance. Show the first two preferences for explicit acceptance.
2. Open the second meeting. Label the second change **Historical replay**. The user accepts an edited rule set with a missing name rule and a new grouping rule. Show `preview2.draft` and leave that preview open.
3. Display `history.versions`. Restore only the name rule from v1 into v2, keeping action grouping. Show `historical` on the verification screen and `stale` on the old sharing screen.
4. Offer **Rebuild from v3**. Compare `preview3.internal` and `preview3.draft`, approve the public copy, then show `history.inbox[0].delivered` and the independent verification result.

## Switch to the local API

Use `http://127.0.0.1:8787` with JSON requests. Read `GET /health` first. GET arguments are query parameters. The browser selects the wallet and agent ID. The agent ID separates projects, for example `release-partners`. The same owner must sign all three versions.

| Call | Browser action |
| --- | --- |
| POST /extract | Supply `{meeting,engine:"fixture"}` for each exact sample or use `"model"` with a configured model. Show the destination before submitting user text. |
| POST /versions | Start with a member of `versionRequests`. Substitute the connected owner, active agent ID and actual extraction ID. Require confirmation for the replay too. |
| POST /preview | Send the scope, second extraction ID, version and audience. Keep the same extraction ID for both previews. |
| POST /approve | Send the scope and preview operation ID. A 409 STALE_VERSION is a real preflight refusal. Offer a new preview. |
| POST /confirm | Send scope, operation ID and txHash for each signed write. Repeat the same confirmation on pending. Do not sign twice. |
| GET /history | Supply owner and agentId. Render the confirmed timeline and the sample inbox. |
| POST /backup | Download the response as JSON. Keep the password separate. |
| POST /verify | Send scope with backup and password, or scope and receipt. Only import a current backup after explicit consent. |
| GET /identity | Supply owner. Keep linked, unlinked and unavailable distinct. |

For a live transaction, compare the connected chain and account against `prepared.chainId` and `prepared.tx.from`. Call the wallet with `{method:"eth_sendTransaction",params:[prepared.tx]}`. Keep drafts on cancellation. In local mode only, use the returned `demoOwner` and `POST /dev/send` with scope and operation ID to try the flow without a browser wallet. That route only signs locally prepared operations on a disposable local chain.
