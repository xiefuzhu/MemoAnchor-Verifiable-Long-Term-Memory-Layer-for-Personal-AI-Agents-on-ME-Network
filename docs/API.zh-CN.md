# MemoAnchor 个人 Agent 接口

**当前联调范围为 4 个只读模拟接口。** 其余 18 个接口只有类型约定，尚未提供服务。本文以当前 `main` 的 [Routes](../packages/schema/index.ts)、[模拟服务](../apps/api/scripts/mock.ts) 和 [示例数据](../fixtures/agent.json) 为准。[OpenAPI 3.1 文件](openapi.json) 可导入 Apifox 或 Swagger。

## 一分钟联调

在仓库根目录使用 Node.js 24.12 或更高版本。首次安装依赖后，后续启动只需在 `apps/api` 执行 `npm run mock`。

```bash
cd apps/api
npm ci
npm run mock
```

| 运行位置 | API 根地址 |
| --- | --- |
| 后端所在电脑 | `http://127.0.0.1:8787` |
| [Android 官方模拟器](https://developer.android.com/studio/run/emulator-networking-address) | `http://10.0.2.2:8787` |
| Android USB 真机，已连接 ADB | 在电脑运行 `adb reverse tcp:8787 tcp:8787` 后使用 `http://127.0.0.1:8787` |

服务仅监听电脑回环地址。端口由 `PORT` 指定，默认 `8787`。GET 参数放在查询字符串中，中文查询使用 UTF-8 URL 编码。响应为 JSON 对象，无统一的 `data` 外层。模拟服务无需登录、钱包、模型或测试币。请使用虚构信息。

## 当前可调的 4 个接口

| 请求 | 按正式约定传参 | 现在实际返回 |
| --- | --- | --- |
| `GET /health` | 无 | 固定 `mode=mock`、`demoOwner`、`agentId=personal`、`recall=text`、`chainId=0`、零合约地址 |
| `GET /memory` | `owner`、`agentId`，可选 `version` | 默认 v2，3 条笔记、2 个快照、1 条操作。只有 `version=1` 返回 v1 的 2 条笔记。 |
| `GET /recall` | `owner`、`agentId`、`q`，可选 `version` | 固定返回旅行偏好 `n1`。查询文本与版本不影响模拟结果。 |
| `GET /identity` | `owner` | 固定返回示例地址、空 `meAddress` 和 `status=unavailable`。未查询真实身份。 |

首先读取 `/health`，用 `demoOwner` 和 `agentId` 组成工作区。模拟服务忽略账户和项目筛选。不能用它验证用户隔离。所有示例中的地址、根、交易哈希和 `verified` 状态都只供界面展示。**`mode=mock` 时始终显示“示例”，不要请求签名或显示真实 ME 验证成功。**

可直接打开 [服务信息](http://127.0.0.1:8787/health) · [当前记忆](http://127.0.0.1:8787/memory?owner=0x1111111111111111111111111111111111111111&agentId=personal) · [查看 v1](http://127.0.0.1:8787/memory?owner=0x1111111111111111111111111111111111111111&agentId=personal&version=1) · [回溯示例](http://127.0.0.1:8787/recall?owner=0x1111111111111111111111111111111111111111&agentId=personal&q=travel) · [身份状态](http://127.0.0.1:8787/identity?owner=0x1111111111111111111111111111111111111111)

### 从哪个字段取数据

| 展示内容 | 字段与含义 |
| --- | --- |
| 时间轴 | `memory.snapshots[]` 中的 `version`、`createdAt`、`noteCount`、`status`。`root` 是本版根，`parentRoot` 是前版根。`txHash` 为交易哈希。 |
| 当前视图 | `memory.version` 是所选版本，`head` 是链上最新版本，可为 `null`。v1 示例中 `version=1` 且 `head=2`。`dirty` 表示本地未存证修改，`restoredFrom` 可为 `null`。 |
| 关联图 | `memory.notes[]` 包含 `id/title/body/tags/links/updatedAt`。`links` 按笔记 ID 关联。示例 v1 只截取前两条笔记，`n2` 仍引用未返回的 `n3`，可跳过该边。 |
| 回溯结果 | `recall.mode` 为 `text` 或 `model`。`hits[]` 的 `note` 为笔记对象，`reason` 为命中原因，`version` 可为空。 |
| 操作审计 | `memory.actions[]` 的 `tool/summary/at` 描述操作，`version/root` 指向关联记忆，`digest` 是操作摘要，`txHash` 可为空。`source` 可缺省。 |
| 身份信息 | `identity.address` 为 EVM 地址，`meAddress` 为 ME 地址。`via` 可为 `main`、`sub` 或缺省。地址关联本身不能证明钱包控制权。 |

切换到 v1 只改变 `version` 和 `notes`。模拟服务仍返回完整的快照列表和操作列表。时间字段为 UTC ISO 8601 字符串。版本与数量按整数处理，地址与哈希按字符串处理。

### 状态字典

| 字段 | 显示含义 |
| --- | --- |
| `Snapshot.status` / `Verification.status` | `current` 当前匹配，`historical` 历史匹配，`mismatch` 内容不一致，`unavailable` 暂时无法核验 |
| `Action.status` | `local` 本地记录，`verified` 已核验，`mismatch` 摘要不符，`unavailable` 暂时无法核验 |
| `Identity.status` | `linked` 已关联，`unlinked` 未关联，`unavailable` 暂时查不到 |
| `Confirmation.status` | `pending` 等待确认，`confirmed` 已确认。此结构仅用于后续交易接口。 |

## 以下 18 个接口仅有约定

**当前请求会返回 HTTP 404。** 功能入口可先隐藏或禁用。不要将 404 显示为链上核验失败。POST 规划使用 `application/json`。表中 `S` 表示把 `owner` 和 `agentId` 两个字段直接放在请求顶层，GET 则放在查询参数。`?` 表示可选。

| 请求 | 参数 | 约定响应 |
| --- | --- | --- |
| `POST /auth/challenge` | S | `nonce, message, expiresAt` |
| `POST /auth/verify` | S + `nonce, signature` | `Login`，含 `token, expiresAt, identity` |
| `POST /agent/run` | S + `q` | `recall, action` |
| `POST /notes` | S + `note`，含 `title, body, id?, tags?, links?` | `Memory` |
| `POST /snapshots` | S | `Prepared` |
| `POST /verify` | S + `version, notes?` | `Verification`，含 `root, computedRoot, status, version, head` |
| `POST /rollback` | S + `version` | `Memory`，拟恢复本机副本，保留链上历史 |
| `POST /actions` | S + `tool, summary, input, output` | `Action` |
| `POST /actions/anchor` | S + `id` | `Prepared` |
| `POST /actions/verify` | S + `id` | `Action` |
| `GET /actions/receipt` | S + `id` | `ToolReceipt` |
| `POST /receipts/verify` | S + `receipt` | `Action` |
| `POST /backup` | S + `password` | `Backup` 加密封装 |
| `POST /import` | S + `password, backup` | `Memory` |
| `GET /operation` | S + `operationId` | `Prepared` 或 `Confirmation` |
| `GET /notes/export` | S | `index, pages[]`，每页含 `id, markdown` |
| `POST /dev/send` | S + `operationId` | `txHash`，仅供未来本地链使用，模拟服务不签名 |
| `POST /confirm` | S + `operationId, txHash` | `Confirmation` |

`Prepared` 是待签交易草稿，字段包括 `kind, chainId, registry, operationId, version, root, digest?, tx`。实际签名、ME Pass 会话、ME ID 绑定以及交易确认仍需要正式后端。接口不接收私钥或助记词。

正式错误结构预留 `{code, message}`。现有模拟服务的未知路由使用 Fastify 默认 `{message, error, statusCode}`。联调时先判断 HTTP 状态码。
