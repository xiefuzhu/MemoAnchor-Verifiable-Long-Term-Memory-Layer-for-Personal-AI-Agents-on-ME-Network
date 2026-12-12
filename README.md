# MemoAnchor

**Verifiable long-term memory for personal AI agents on ME Network.**

An agent should be able to explain which memory it used, when that memory changed and who attested to an action. The shared client contract covers linked notes, recall, snapshot history, rollback and tool receipts.

[Frontend handoff](docs/FRONTEND.zh-CN.md) · [Wire types](packages/schema/index.ts) · [Sample workspace](fixtures/agent.json) · [Solidity registry](contracts/MemoryRegistry.sol)

## Start the frontend baseline

Use Node.js 24.12+ from the repository root.

```bash
cd apps/api
npm ci
npm run mock
```

Open `http://127.0.0.1:8787/health` and `http://127.0.0.1:8787/memory`. This is a read-only UI fixture. All displayed IDs and statuses are illustrative. Do not sign fixture data.

`npm run me:proof` checks the shared ME Hub testnet deployment and an isolated connectivity anchor. No new personal snapshot or tool receipt is claimed by that evidence. The initial baseline does not assume an existing background daemon, vector store, idle consolidation pipeline or ME Pass session.

Build the web client in `apps/web/` from `main`. The earlier meeting prototype is preserved at tag `archive/meeting-agent-20261212`.
