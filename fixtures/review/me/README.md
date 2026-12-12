# The same approval before and after a correction

A project lead reopened a draft that used the internal name **Northstar**. The draft still matched its archived version. In the meantime, the organizer had restored the naming rule. Could the old window still approve the draft?

Run `npm ci` and `npm run me:review` from `apps/api` with Node.js 24.12+. No wallet, private key, model or test tokens are required. This check contacts ME Hub testnet. The RPC must retain the recorded blocks and their execution state. Use `ME_RPC_URL` for another endpoint on the same testnet. When a node cannot serve historical state, the test remains unverified on that node.

If a node retains the receipts but has pruned execution state, run `npm run me:review -- --latest`. This still verifies the signed history and rejection against current state. It explicitly skips the historical comparison. The same option works with `npm run me:reader -- --latest`.

## 1. Inspect four signed transactions

All four transactions are on ME Hub testnet (`mechain_400-1`, EVM chain `400`). The agent ID is `release-partners`. The organizer used a dedicated test account. No ME ID association is asserted.

| Height | Change | Inspect the Hub result |
| --- | --- | --- |
| 5805482 | v1 adopts the public name and review rules from the first meeting. | [First root](https://beta-hub-26657.explorer-testnet.me/tx?hash=0xDAF257D39BF1891E01ED1EC4675DA523534308930D2420331F74DB0E25DFF3BB) |
| 5805484 | v2 adds grouping by owner and drops the public name during an explicit edit replay. | [Second root](https://beta-hub-26657.explorer-testnet.me/tx?hash=0x605F55687C529E7205689A5CCCB5FF5E2E1FBDDDE92A538720F5AA9152D67D28) |
| 5805486 | v3 restores only the public name, keeping the review and grouping rules. | [Third root](https://beta-hub-26657.explorer-testnet.me/tx?hash=0x0893AC9D811458EC6550E144C949DB9FC2A0CB56AAFF0C4AE54028E149E63F99) |
| 5805490 | The organizer approves the corrected v3 partner update. | [Approval](https://beta-hub-26657.explorer-testnet.me/tx?hash=0x7BD296CB0A3B542EA62810E11127CAA69CEE2FCFA3AEAFF4761127910D737609) |

- Organizer `0xB75B3f6356a40EFb73d380ca53aaa6b45bD66F53`
- Registry `0x2299fF43385cA29AAdd2c5C588a12B0528756Fa9`
- EVM approval `0x463bf90c54490d94bfe68c87006e1bd391e3db8b3646969fb4e3b7d7a2550796`

[Transaction records](transactions.json) pair the EVM and Hub hashes with the block, charge and refund. The four net fees total 0.0004 test MEC. Run `npm run me:proof` to check [deployment and the separate first anchor](../../../contracts/evidence/me-testnet-deployment.json) under a different account.

## 2. Change only the block

Use the exact transaction object in [window.json](window.json). The sender, registry, version, root, operation ID and digest are identical. A read-only `eth_call` executes the contract without storing an approval or charging a fee.

| ME block | Latest version | Return value | Interpretation |
| --- | --- | --- | --- |
| 5805484 | 2 | `0x` | The call completed. The Solidity function returns no bytes. |
| 5805486 | 3 | `StaleVersion(2, 3)` | v2 still matches its root. The operation ID is unused. The version check prevents approval. |

To run only this comparison, start Git Bash in the repository root. Node.js 24 can send the two RPC requests directly without installing packages. The second response should contain revert data starting with `0x90e68956`. The complete reader also checks contract identity and decodes the error.

```bash
node --input-type=module <<'JS'
import window from './fixtures/review/me/window.json' with { type: 'json' }
const url = process.env.ME_RPC_URL || 'http://118.175.0.249:8545'
for (const block of [window.before, window.after]) {
  const res = await fetch(url, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: window.method,
      params: [window.transaction, block.blockTag] })
  })
  console.log(block.height, await res.json())
}
JS
```

## 3. Verify the copies independently

[Both previews](summary.json) use one extraction from the second of [two fictional transcripts](../../meetings.json). The organizer used Qwen2.5 1.5B Instruct locally through llama.cpp. The internal text stays fixed. The corrected public body and all three public citations use **Autumn Release**. Lin's deadline remains unspecified.

| Sample | Expected outcome |
| --- | --- |
| [v2 backup](v2.json) | Historical root matches. The reader refuses import. |
| [v3 backup](v3.json) | Current root matches. A fresh, read-only database imports all three versions. |
| [Edited, re-encrypted backup](tampered.json) | Decryption succeeds. The modified source breaks the commitment. |
| [Original receipt](receipt.json) | The approval event, approved copy and delivered copy agree. |
| [One altered quote](receipt-altered.json) | The approved copy still matches. The delivered copy fails. |

Use `npm run me:reader` to keep the service open. Try [a different input](../README.md#try-a-different-input) with the public sample password `public-demo-only`. The on-chain event establishes which digest the wallet approved. Delivery here means insertion into a local demonstration inbox. It cannot establish that an external recipient read a message.
