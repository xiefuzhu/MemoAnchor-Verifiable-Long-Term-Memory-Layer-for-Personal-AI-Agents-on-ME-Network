# A four-minute walkthrough

**Audience** · Recurring project leads sharing summaries with external partners.

**Question** · Why would a genuine, unmodified meeting archive be unsafe to publish?

## Technical recording

The [English subtitle track](MemoAnchor.en.srt) follows the 3 minute 55 second technical cut. It uses synthetic English narration. Both meetings are fictional. The recording presents the actual model outputs, API evidence and ME testnet records. The browser filming outline below has its own timeline.

| Start | Recording | Verifiable source |
| --- | --- | --- |
| 00:00 | A partner draft exposes the internal name. Ada's first rule explains why. | [Transcript lines](../fixtures/meetings.json) |
| 00:35 | Local Qwen extraction identifies Ben and Lin. The organizer replays a missed preference. | [Model evidence and previews](../fixtures/review/me/README.md) |
| 00:59 | Restore only the name. Compare both public copies with one fixed extraction. | [Recorded previews](../fixtures/review/me/summary.json) |
| 01:38 | A fresh reader distinguishes historical, current and edited archives. | `npm run me:review` |
| 02:07 | Check the registry, its first anchor and three meeting revisions. | `npm run me:proof` and [the meeting transactions](../fixtures/review/me/transactions.json) |
| 02:35 | Hold the request fixed. The v2 call passes at 5805484 and fails at 5805486. | [Two read-only calls](../fixtures/review/me/window.json) |
| 02:51 | The signed ME approval and local inbox agree. An altered delivery breaks the match. | [Original](../fixtures/review/me/receipt.json) and [changed delivery](../fixtures/review/me/receipt-altered.json) |
| 03:31 | Install the locked dependencies and repeat the checks. | [Reviewer instructions](SUBMISSION.md) |

## Set up a live browser recording

For a local rehearsal, open `apps/api` and run `npm run showcase`. For a real local model, configure the two local paths and run `npm run showcase:offline`. Wait for the publisher and reader URLs. Use the demo owner from `GET /health`, agent ID `release-partners`, and the sample password `public-demo-only`. This preloaded session is for inspecting the timeline and evidence. For a live creation sequence, use a different agent ID and the steps below.

For the recorded ME testnet session, run `npm run me:reader` on a separate port or stop the local rehearsal first. Open `/review/summary.json` for the signed meeting owner and `/review/window.json` for the two calls. Show [the approved v3 transaction](https://beta-hub-26657.explorer-testnet.me/tx?hash=0x7BD296CB0A3B542EA62810E11127CAA69CEE2FCFA3AEAFF4761127910D737609) alongside the delivered and edited receipts. The service cannot sign. The organizer signed three versions and one approval. The old request was checked with `eth_call`, so there is no failed transaction hash.

For an additional signed meeting demonstration, connect a funded EVM-compatible testnet wallet. Start one service with `npm start` or `npm run start:offline`. Set `READ_ONLY=1` on a second device with an independent RPC connection, matching chain ID and trusted registry address. Start its API. Use the same expected owner and agent ID. The reader needs neither a signing key nor model credentials.

## Filming outline

| Time | On screen | Narration |
| --- | --- | --- |
| 0:00–0:30 | Open a partner draft containing Northstar. Jump to the cited line. | “This draft is genuine. It still exposes our internal codename. How can both things be true?” |
| 0:30–1:15 | Open meeting one. Review the source of the naming and approval rules. Show the labelled edit replay. | “Our organizer adopted two instructions. During a later edit, the naming rule was dropped while tasks were grouped by owner. We deliberately replay that mistake.” |
| 1:15–2:05 | Extract meeting two once. Keep the v2 preview open. Restore only publicName in another window. | “We keep the original extraction and restore one preference. Grouping survives. The public draft and its citations now use Autumn Release. Lin owns the FAQ. No deadline has been agreed.” |
| 2:05–3:10 | Verify v2 on the reader. Attempt approval in the old window. Rebuild from v3, approve and inspect the transaction. | “The archive matches its historical root. The current version is three. A read-only call catches the stale request before signing. We review the current text and approve its exact digest.” |
| 3:10–4:00 | Open the actual inbox object. Recompute the approval and delivery digests. Edit a copy of one citation and retry. | “The reader checks two copies independently. An altered quote breaks the match. The ledger proves approval. The delivery record comes from this application.” |

## What to capture

- State the actual network and extraction mode. When using sample extraction, label it explicitly. When demonstrating the network probe, show the block and `eth_call` label.
- For a live run, capture the deployed address, deployment hash, version hashes, stale revert data and final approval hash. Use a new agent ID for re-recording. Keep the same publishing wallet across versions.
- The reader can inspect v2 even if the original publisher is unavailable. Import requires the latest verified archive. A failed password or invalid archive must leave existing history intact.
- To check a live export outside the browser, configure the expected ME network and registry, then run `npm run me:verify -- PATH 0xOWNER AGENT_ID`. For an archive set `BACKUP_PASSWORD` in the ignored local environment. For receipts leave it unset.
- Publish only synthetic demo material. Never include live credentials, private transcripts or a real archive password in screenshots.

## Submission handoff

Include the target user, problem, core behavior and ME integration in English. Supply the repository link, final commit, local instructions or live entry, and English narration or subtitles for the 3–5 minute video. Use the team's registration details only in the official submission. Keep wallet-generated network records distinct from the disposable rehearsal.

[HARBOR submission requirements](https://www.mec.me/en-US/hackathon/harbor)
