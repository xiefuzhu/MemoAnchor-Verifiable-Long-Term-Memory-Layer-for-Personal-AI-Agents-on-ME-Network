# Browser handoff

Use `flow.json` for offline screen design. Its addresses, hashes and transaction data are illustrative. **Never send these values to a wallet.** The shared request and response types live in [packages/schema](../packages/schema/index.ts). Only import types, no API dependencies. Use independent browser and server lockfiles.

## Two-model UI

For a chat publisher with `reviewModel`, follow the [independent review sequence](../apps/api/README.md#independent-meeting-review). Keep the proposal ID and the reviewed ID separate. Label the first result as provisional. Display review issues and source lines to the author only. Review again from the original ID after changing versions, audience or edits. The built-in fixture demo below stays available without inference.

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
| GET /extraction | Supply the saved `extractionId`. Map a line ID back to its speaker and exact text in `meeting.lines`. |
| POST /versions | Start with a member of `versionRequests`. Substitute the connected owner, active agent ID and actual extraction ID. Require confirmation for the replay too. |
| POST /preview | Send the scope, second extraction ID, version and audience. Keep the same extraction ID for both previews. |
| GET /operation | Supply owner, agentId and operationId. Restore the exact draft after cancellation, or retrieve a completed confirmation after a lost response. |
| POST /approve | Send the scope and preview operation ID. A 409 STALE_VERSION is a real preflight refusal. Offer a new preview. |
| POST /confirm | Send scope, operation ID and txHash for each signed write. Repeat the same confirmation on pending. Do not sign twice. |
| GET /history | Supply owner and agentId. Render the confirmed timeline and the sample inbox. |
| GET /receipt | Supply owner, agentId and the delivered operationId. Download the actual inbox JSON for the independent reader. |
| POST /backup | Download the response as JSON. Keep the password separate. |
| POST /verify | Send scope with backup and password, or scope and receipt. Only import a current backup after explicit consent. |
| GET /identity | Supply a public `me1…` or EVM address as owner. Keep linked, unlinked and unavailable distinct. Use the returned `address` in other calls and verify the connected signer separately. |

For a live transaction, compare the connected chain and account against `prepared.chainId` and `prepared.tx.from`. Call the wallet with `{method:"eth_sendTransaction",params:[prepared.tx]}`. Keep drafts on cancellation. In local mode only, use the returned `demoOwner` and `POST /dev/send` with scope and operation ID to try the flow without a browser wallet. That route only signs locally prepared operations on a disposable local chain.

## Edit and resume

Use `previewRequest`, `editedPreviewRequest`, `operationRequest` and `savedOperation` in [flow.json](flow.json) as request or response shapes. Replace all sample IDs. Keep each tab's operation ID separate until the corresponding transaction has been confirmed.

- A rule may apply to a subset of audiences. See `scopedVersionRequest.change.audiences`. Omit this field to use the rule across audiences. Audience matching ignores case. Restoring a rule keeps its original audience list.
- A changed body or set of citations goes to `POST /preview` with `edit: { body, citationIds }`. Omitted fields reuse the generated text or citations. Quote text is taken from the saved meeting. The API reapplies the name rule and returns a fresh digest and operation ID. Show the returned draft before requesting a signature.
- A wallet cancellation leaves the draft available. If a hash exists, retry `POST /confirm` with the same hash. A 409 `STALE_VERSION` requires rebuilding at the latest version. If `head` is null, keep the draft pending until the network can be checked.
- Render public output from `receipt.delivered.draft` only. Source lines are internal and may contain confidential names.

## Multiple products, evidence and the recipient view

For a slow model, use the [job endpoints](../apps/api/README.md#long-meetings). Do not resubmit the transcript on each poll. Use the same publisher to resume by job ID.

- A decision or task can have `sourceLineIds` in meeting order. Fall back to `[lineId]`. Render the linked turns together for internal review. Two tasks can share the same primary line.
- Keep all `publicName` rows. `id` denotes a type, not a unique product. Show `from`, `to`, `audiences` and the supporting line. `adopt: ["publicName"]` selects all mappings from the extraction. To target one alias, add `nameFrom` to the change, including when removing or restoring. Omitting `nameFrom` on removal removes every public name. The version's `rules` contain the mappings. `preview.applied` lists types only.
- A candidate's audience applies unless the organizer explicitly supplies `change.audiences`. Unscoped rules apply to every audience. Do not silently override a partner-only rule with an all-audience default.
- Display `extraction.candidateIssues` as a prompt to check the source. Missing source lines, unsupported pairs and spacing-only changes are excluded from `candidates`. The reviewer checks semantic relevance. Use the latter for adoption, keeping the other findings available.
- Mark explicitly private utterances with `private: true` on the meeting line. This limits the outgoing copy, not the input sent to the model. Author-only `restrictions` may contain sensitive source fragments. Automatic filtering handles explicit restrictions and identified terms, and still needs human review.
- Show `preview.internal` only to the editor. Display `preview.draft.body` and `preview.draft.citations` together exactly as returned. Never expand an outgoing quote back to the original meeting line. Source IDs can point to a public fragment of a longer internal statement. Always preview again after changes.
- Dual-model mode stores `review.publicCitationIds` separately from the internal sources. A quote must also survive the author's selection and privacy filtering. Use only `preview.draft.citations` when showing the recipient view.
- Optional `preview.disclosure` contains `filteredLineIds`, `missingCitationIds`, `bodyEdited` and `bodyFiltered`. Missing citations can result from an edit or a fully suppressed line. These hints stay with the editor. A pending draft created before filtering may need to be rebuilt (`PREVIEW_OUTDATED`).
- Receipt verification covers the approved and delivered data. It cannot establish that every claim is factual or appropriate for the chosen audience.

## Ready-to-use reader

In `apps/api`, run `npm ci` and choose one reader. Both bind to `http://127.0.0.1:8788`. Set `REVIEW_PORT` to change the port. No wallet, model or publisher database is needed.

| Command | Evidence available |
| --- | --- |
| `npm run me:reader` | [Signed meeting on ME Hub testnet](review/me/README.md). Use `/review/transactions.json` to link to each transaction and `/review/window.json` for the before and after calls. |
| `npm run sample:reader` | Separate Anvil checkpoint with local receipts. Works offline after installation. |

Read `/review/summary.json` for `owner`, `agentId` and `extractionId`. Fetch `/history` and `/extraction` using these values. Send `/review/receipt.json` and `/review/receipt-altered.json` to `POST /verify` in turn. Both have a valid approval. Only the first delivery matches. The reader's own inbox is empty. See [the five inputs and sample request](review/README.md#try-a-different-input).

If a node no longer serves historical contract state, `npm run me:reader -- --latest` verifies the signed history and today's rejection. Display the two heights in `window.json` as recorded evidence in that mode.
