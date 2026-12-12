# MemoAnchor 个人 Agent 前端基线

从 `main` 开始，前端独占 `apps/web/`。后端维护 [共享类型](../packages/schema/index.ts)。无需钱包、网关或密钥就能开始开发。

```bash
git fetch origin
git switch -c feat/personal-web origin/main
cd apps/api
npm ci
npm run mock
```

已有未提交前端代码请先保存，再在原分支合入 `origin/main`。默认 API 为 `http://127.0.0.1:8787`。`GET /health` 读 `demoOwner` 和 `agentId`，以 `?owner=…&agentId=personal` 获取 `GET /memory`。离线用 [agent.json](../fixtures/agent.json)。`mode=mock` 必须标「示例」，不能连接钱包。此模式只提供读接口。

| 页面 | 数据与交互 |
| --- | --- |
| 记忆时间轴 | `snapshots` 新到旧，`notes[].links` 是其他笔记 ID。用 `GET /memory?owner=…&agentId=personal&version=1` 的版本参数查看历史。`dirty` 表示本地改动。 |
| 语义回溯 | `GET /recall` 带 `q`，每个命中展示笔记、来源版本和原因。`mode=text` 表示文本检索。 |
| 操作审计 | `actions` 展示工具、摘要、时间、关联版本、摘要哈希及签名状态。`local` 不能显示为已验证。 |
| 身份与设备 | `GET /identity?owner=…` 返回地址关联信息。`linked` 仅表示链上关联，不能代替钱包签名。 |

`POST /verify` 核对快照。`current` 当前、`historical` 完整但过时、`mismatch` 篡改警报、`unavailable` 暂无法核验。`POST /rollback` 把历史恢复为本机工作副本，已有链上记录保留。`POST /snapshots` 和 `POST /actions/anchor` 只准备交易，钱包返回哈希后调用 `POST /confirm`。详细入参见 `Routes`。
