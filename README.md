# MemoAnchor

A meeting agent for project leads who need to share a public update without exposing internal names. A previously approved rule may go missing when memories are reorganized. MemoAnchor links each decision to the original utterance and checks whether the preview still uses the latest approved memory.

The demo uses two fictional meetings. The organizer restores one missing rule, keeps a newer grouping preference and changes the public name from **Northstar** to **Autumn Release**. A contract on an EVM network checks the current version before accepting an approval. Meeting text stays off chain.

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
