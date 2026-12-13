# MemoAnchor Flutter 移动端实现计划

> 基于 `main` 的 `76856fb`。本文是开发与验收计划，尚未创建 Flutter 工程。首版平台已确定为 Flutter，优先 Android。`apps/mobile/`、依赖、路由和里程碑均为建议，iOS 后续单独验收。

## 1. 首版要交付什么

让用户在手机上完成一次能够复查的记忆变更。用户说出偏好，查看 Agent 写入的笔记，确认快照，修改偏好后比较两个版本，再从检索命中追溯到签名版本。最后用一份改过的副本展示核验告警，并把旧版恢复为新版本。

首版采用两套可独立演示的环境。可写流程跑在本地临时链上，真实 ME Hub 存证使用公开样例核验。界面持续显示环境，切换时清空上一工作区视图。只有在真实钱包、目标合约和链上结果分别验收后，才展示真实钱包写入能力。

| 优先级 | 交付内容 | 完成依据 |
| --- | --- | --- |
| P0 | Android 客户端、手工记忆、模型记忆、回忆、版本对比、核验、恢复、回执、ME Pass 沙盒、ME 只读样例 | 第 11 节的核心用例有可复查结果，模型或网络缺失的用例单独标记 |
| P1 | 真实登录与钱包发送、独立回执复验、ME-DA 回读、Markdown 导出、加密迁移 | 每项分别记录环境和结果，真实签名需要钱包支持 |
| P2 | 外部工具上报、iOS 适配 | 明确接入方与设备后再排期 |

本期不计划实现通用聊天、后台自动签名、客户端私钥托管、链上还原笔记、直接发布 DA 批次。当前接口没有通用流式聊天、删除笔记或跨设备自动同步路由。页面不提供相应操作。

### 依据与边界

- [前端基线](FRONTEND.zh-CN.md) 和 [README](../README.md) 描述了 `apps/web/` 与四个功能面。移动端沿用业务要求，建议单独放在 `apps/mobile/`，保留 Web 目录约定。
- [接口说明](API.zh-CN.md) 与 [ME Pass 联调](ME-Pass.zh-CN.md) 提供业务语义和环境说明。[OpenAPI](openapi.json) 与 [Routes](../packages/schema/index.ts) 用于核对请求和响应。
- [服务端路由](../apps/api/src/server.ts)、[输入校验](../apps/api/src/input.ts)、[Mock 服务](../apps/api/scripts/mock.ts) 用于核对模式限制、权限和边界。遇到文档差异，先记录最小复现和实际返回，再更新客户端契约测试。

## 2. 第一次联调

按 [后端配置](../apps/api/package.json) 准备 Node.js，版本约束为 `>=24.12`。以下命令从仓库根目录开始，首次安装或锁文件变化时运行 `npm ci`，保留可选依赖。每次只启动一种模式。

```bash
cd apps/api
npm ci
npm run mock
```

| 在 `apps/api` 运行 | 用途 | 允许的界面与操作 |
| --- | --- | --- |
| `npm run mock` | 固定示例 | 仅健康检查、记忆、检索、身份四个 GET。标记“示例”，禁用钱包、写入、真实差异和核验 |
| `npm run dev` | 本地 EVM，文本检索 | 演示地址免登录，手工编辑、历史、签名与核验。启动时已有两版数据 |
| `npm run dev:magpie` | 本地 EVM 与模型 | 增加自然语言写入和模型检索。需本机模型网关可用，使用虚构数据 |
| `npm run dev:pass` | 本地 ME Pass 沙盒 | 先模拟授权再读工作区，发送交易也带会话。可追加 `-- --magpie` 联调模型 |
| `npm run dev:me` | ME 公开只读样例 | 可看历史、差异和证据。POST 仅开放 `/verify`、`/actions/verify`、`/receipts/verify` |
| `npm start` | 持久化 ME 工作区 | 通过钱包或已配置的 ME Pass 登录。真实交易交给钱包，禁止调用 `/dev/*` |

**Android 连接方式**

| 运行位置 | API 基址 | 说明 |
| --- | --- | --- |
| 电脑 | `http://127.0.0.1:8787` | 先验证 `/health` 可读 |
| Android 官方模拟器 | `http://10.0.2.2:8787` | 模拟器里的 `127.0.0.1` 指向模拟器自身 |
| USB 真机 | `http://127.0.0.1:8787` | 电脑先运行 `adb reverse tcp:8787 tcp:8787`，拔线或重连后复查转发 |

后端监听电脑回环地址。开发版仅为调试地址配置必要的 Android 明文访问，发布版不全局放开 HTTP。独立手机离开开发机后如何访问私人后端仍需确定，真实发布前要验证服务部署、传输保护和设备可达性。安装 APK 本身不会启动电脑上的 API。

第一轮连通性检查依次读取 `/health`、带工作区的 `/memory`、`/memory?…&version=1`。Mock 检索始终返回固定内容，不能用于判断搜索质量。`dev` 每次重启会生成新地址，旧版数据随临时链退出而丢弃。

## 3. 启动、授权与工作区隔离

```mermaid
flowchart TD
    Start[启动或切换服务] --> Health[读取 GET /health]
    Health -->|失败| Retry[显示连接设置和重试]
    Health -->|mock| Sample[示例工作区]
    Health -->|me 且 readOnly| Public[公开样例工作区]
    Health -->|local 且无沙盒| Local[本轮演示地址]
    Health -->|local 沙盒或可写 me| Auth[恢复会话或登录]
    Auth -->|成功| Scope[采用登录返回的工作区]
    Sample --> Load[读取 GET /memory]
    Public --> Load
    Local --> Load
    Scope --> Load
    Load -->|成功| Home[首页]
    Load -->|401| Auth
```

### 3.1 能力判断

由 `CapabilityPolicy.fromHealth()` 集中推导入口，页面和仓库层共用同一套判断。未知模式、缺失必需地址或网络信息时显示配置异常，禁止签名。

| 条件 | 客户端决策 |
| --- | --- |
| `mode=mock` | 优先级最高，即使没有 `readOnly` 字段也只允许四个 GET |
| `readOnly=true` | 使用 `demoOwner` 与 `agentId`，隐藏登录、编辑、回滚、交易和迁移写入 |
| `mode=local` 且 `mePass=sandbox` | 用演示地址发起授权，登录成功后加载私人数据 |
| `mode=local` 且未启用沙盒 | 仅本轮演示地址免登录，`/dev/send` 仅供该地址 |
| 可写 `mode=me` | 用户选择账户，核对链与合约，恢复匹配会话或登录 |
| `recall=model` 且工作区可写并已获访问权 | 开启“记住一句话”。其他可写环境保留手工编辑 |
| `head=null` | 展示“暂时无法读取链上版本”。有权限时允许本地编辑，暂停依赖最新链状态的操作 |

工作区缓存键建议包含 `baseUrl + chainId + registry + owner + agentId`。会话仅向匹配的服务发送。切换服务、地址、Agent 或退出登录时，取消请求和轮询，清空可见笔记、检索结果与证明。对晚到响应检查工作区和请求序号。待确认交易按原工作区隔离保存，切回并重新授权后再恢复。

### 3.2 登录路径

**ME Pass**

1. `mePass=off` 或缺省时隐藏入口。`sandbox` 使用模拟决定。`configured` 表示后端已配置，实际拉起方式仍依赖获批平台能力。
2. `POST /auth/me-pass/start` 传 `owner, agentId`。使用返回的规范化工作区和 `expiresAt`，将 `pollToken` 仅留在发起设备的内存中。
3. 沙盒调用 `POST /dev/me-pass`，传 `authCode, decision`。真实平台按获批方式交接授权信息。`GET /auth/me-pass/callback` 由平台调用，客户端不请求回调地址。
4. `POST /auth/me-pass/poll` 传 `authCode, pollToken`。`pending` 时每两秒串行轮询，过期、取消、离开页面时停止。回到前台先检查过期时间。
5. `approved` 只领取一次 `login`。`cancelled` 返回登录页，`denied` 提示地址不匹配，`expired` 允许重新申请。成功响应丢失且无法领取时重新发起授权。

**钱包挑战**

1. `POST /auth/challenge` 传地址与 Agent，可接受 `me1…` 或 `0x…`。核对返回地址、网络、合约和原文。挑战五分钟内单次有效。
2. 将返回的 `request` 原样交给支持 `personal_sign` 的钱包，保留参数顺序、编码和换行。
3. `POST /auth/verify` 传 `owner, agentId, nonce, signature`，使用 65 字节签名。后续按登录返回的规范化 `0x` 地址和 Agent 发送请求。

两条路径均按 `expiresAt` 管理会话，当前有效期八小时，服务重启可能提前失效。受保护请求使用 Bearer 认证。发生 `401` 时终止当前自动重试，保留可恢复的编辑状态，重新授权到原工作区后由用户决定是否提交。`GET /identity` 的 `linked` 只表示 ME ID 关联。登录、身份关联、交易签名分别展示。

## 4. 页面与交互

采用“首页、记忆库、审计、我的”四个常驻入口。记忆写入和检索从首页进入。底部导航保留各自滚动位置，历史版本只读，返回首页恢复当前工作副本。

| 建议路由 | 首屏信息 | 主要动作与异常处理 |
| --- | --- | --- |
| `/connect` | 当前服务、网络、连接结果 | 修改调试地址并重试。失败时不静默切换示例 |
| `/login` | 地址、Agent、可用授权方式 | 展示等待、拒绝和过期。授权完成前不展示私人笔记 |
| `/home` | 模式、记忆数、最近签名版本、草稿状态 | “记住”和“回忆”分开。空工作区显示首条记忆引导 |
| `/memory` | 标题、正文摘要、标签、更新时间、来源 | 本地标签筛选与排序。列表排序不改动原始核验材料 |
| `/memory/:id` | 原文、来源、标签、关联笔记 | 按同版 `links` 跳转，缺失目标提示不可用，避免递归展开循环关联 |
| `/edit` | 标题、正文、标签、关联选择 | 保存中防连点，离开未提交的表单前确认，提示手工接管影响 |
| `/remember` | 原话输入、模型数据提示 | 提交后展示新增或修改项，可前往手工修正及存证 |
| `/recall` | 问题、只读检索或记录操作、来源版本 | 展示命中原因、版本、证明入口。区分空结果、模型故障和文本检索 |
| `/history` | 新到旧的快照、恢复来源、候选草稿 | 选择两个版本对比，允许选择当前草稿作为终点 |
| `/history/:version` | 笔记数、时间、根、父根、交易哈希 | 核验整版、查看当时笔记、恢复到工作副本 |
| `/diff` | 两端版本及可信状态、变化字段 | 分组显示增加、修改、移除。变化为空仍显示版本与根 |
| `/audit` 与 `/audit/:id` | 工具、摘要、版本、时间、执行来源、核验状态 | 查看输入输出摘要、存证、复验和 DA 证据 |
| `/transaction` | 环境、账户、合约、操作类型、版本、根和摘要 | 确认、拒签、等待、断线恢复，禁止重复发送 |
| `/profile` 与 `/backup` | 身份、网络、服务、会话、迁移 | 导出、导入、冲突处理、退出登录 |

首页仅依据 `notes.length` 展示当前条数。`dirty` 是整份工作副本的状态。需要显示变更条数或给某条笔记标记修改时，依据同一版 `changes` 计算。没有差异数据时只展示“有未存证修改”。

长地址与哈希在列表缩写，详情支持完整查看与复制。状态同时使用文字和图标。核验失败优先展示具体原因和下一步。设计验收覆盖小屏、大字体、深浅主题、键盘弹出、长正文与长哈希，按真实设备截图检查遮挡和截断。

## 5. 记忆与证据的业务规则

### 5.1 写入与检索

- **手工保存**。`POST /notes` 新增时省略 `id`，修改时传已有 ID。标题、正文必填。省略 `tags` 或 `links` 保留原值，传空数组明确清空。手工接管后模型不能原地改写该笔记。用返回的 `Memory` 更新当前工作副本。
- **自然语言写入**。`POST /agent/remember` 会立即写入本地草稿。提交前提示本次原话会交给模型。`saved` 后展示 `changes`、关联 `action.id` 与候选根，刷新记忆。`unchanged` 时 `action=null`，不触发签名。提取有误时可手工修正。
- **只读回忆**。`GET /recall` 支持指定版本，每条命中展示 `note, version, reason`。`version=null` 标注草稿。`mode=text` 标为文本检索。无匹配是正常结果。
- **记录一次操作**。`POST /agent/run` 返回 `recall` 和 `action`，同时刷新审计列表。它不会创建记忆笔记。只读查询和产生回执的操作需由用户明确区分。
- **候选快照**。后端默认在停止编辑约 30 秒后整理候选，手动准备快照或执行 Agent 可能提前产生候选。客户端在页面恢复或用户刷新时重取 `Memory`，不以本地计时结束推断存证成功。

### 5.2 历史、对比与恢复

| 数据 | 展示与处理 |
| --- | --- |
| `head` | 链上最高版本，可为 `null`。不要用当前选中版本代替 |
| `version` | 当前所选版本或草稿基线。新工作区为 0，不能请求 `version=0` 的历史 |
| `dirty` 和 `candidate` | 草稿可以暂时没有候选。候选有根、版本和时间，尚无已确认交易 |
| `restoredFrom` | 恢复来源，历史中仍保留其他已签名版本 |
| `changes[]` | 按 ID 展示 `kind, before, after, fields`。缺失一侧为 `null`，可展开标签、关联和时间变化 |

`GET /memory/diff` 省略两端时优先比较最新签名版与草稿，无草稿时比较最近两版。`from=0` 代表空集，`to` 只接收正整数签名版。草稿端的 `version=null`，`root` 也可能为空。对比结果只说明差异，可信状态单独读取。

恢复前展示目标版本、当前草稿和覆盖影响，默认允许取消。确认后才调用 `POST /rollback`。返回后展示 `dirty` 与 `restoredFrom`，提示“已恢复到工作副本，尚未存证”。用户再次确认快照才产生新版本。已有链上历史保留。备份仅覆盖已签名内容，不能承诺找回被替换的未签名草稿。

### 5.3 完整性核验

| 方式 | 提交材料 | 结果边界 |
| --- | --- | --- |
| 版本存档 | `POST /verify` 传工作区与 `version` | 后端核对该版本存档。私人工作区需要授权 |
| 整份副本 | 再传该版完整 `notes` 数组 | 差异可定位时展开 `changes`。缺少变化详情时保留告警 |
| 单条笔记 | 已签名版本检索时设置 `includeProof=true`，再提交 `notes:[note]` 与 `proof` | 可在同网络与合约下独立核验其属于该版本，无法证明事实本身正确 |

核验路径保留原始 JSON 对象和字段缺省状态。展示时间可转为本地时区，提交时保留原始 UTC 字符串。禁止重新格式化正文、调整标签或关联顺序、将缺失 `origin` 补为 `null`。测试篡改时深复制后仅修改副本，绝不对原件调用编辑接口。

| 状态 | 用户看到的结果 |
| --- | --- |
| `current` | 当前签名版内容匹配。如另有草稿，单独提醒草稿未核验 |
| `historical` | 历史版本完整，标明当前已存在更新版本 |
| `mismatch` | 内容与证据不符，显示可定位字段，禁止显示成功 |
| `unavailable` | 暂无法核验，保留最近数据并提供重试 |

## 6. 交易、审计和断线恢复

### 6.1 共用签名流程

```mermaid
sequenceDiagram
    actor U as 用户
    participant C as Flutter
    participant A as API
    participant W as 本地模拟发送或真实钱包
    U->>C: 确认快照或回执存证
    C->>A: POST /snapshots 或 /actions/anchor
    A-->>C: Prepared
    C->>C: 核对工作区、交易目标和根，保存 operationId
    C->>W: 本地传 operationId，真实钱包发送原样 tx
    W-->>C: txHash
    C->>C: 先保存原交易哈希
    C->>A: POST /confirm
    loop pending 且未取消等待
        C->>A: 使用相同 operationId 和 txHash 再确认
    end
    A-->>C: confirmed
    C->>A: GET /memory
    A-->>C: 最新快照、草稿与操作记录
```

1. 同一操作只允许一个发送任务。准备后核对 `kind, chainId, registry, version, root`，操作回执再核对 `digest`。校验钱包账户等于 `tx.from`，`tx.to` 为目标合约，`value` 为 `0x0`，展示用户确认摘要。任何不一致停止发送。
2. 本地仅用 `POST /dev/send`，`dev:pass` 下必须携带会话。[本地发送实现](../apps/api/src/agent.ts) 在返回前登记 `pending` 与哈希。真实钱包原样提交 `tx`，不得重写 `data`。拒签后保留草稿。
3. 交易恢复记录建议保存工作区键、`kind, operationId, txHash?, phase`。钱包调用前先记为已发起，返回哈希后先持久化再请求确认。`pending` 串行退避重查，用户离开时停止前台等待，保留恢复入口。
4. 重启或发送响应丢失后先查 `GET /operation`。返回 `Confirmation` 时，已确认则刷新，待确认则使用返回的原哈希继续 `/confirm`。若与已保存的哈希冲突，停止并提示核对。返回 `Prepared` 时按以下情况处理。
   - 已有原哈希，直接补确认。
   - `phase` 明确尚未发起发送，回到用户确认页。
   - 已发起或阶段未知且无哈希，禁止自动重发。真实钱包从交易历史找回原哈希。本地模拟发送稍后重查 `/operation`，仍无登记则标记结果未知，保留操作 ID 供排查。
5. `confirmed` 后重新读取工作区，核对目标版本或回执。签名中产生的新编辑仍应显示为草稿。刷新失败时只重试读取，保留已确认结果。

### 6.2 操作审计

`source=agent` 表示后端实际执行，`reported` 表示外部上报，缺省时标记“来源未知”。`status=local` 仅表示本机记录。使用 `POST /actions/verify` 返回的 `verified / mismatch / unavailable` 更新状态。已核验的外部上报只能证明对应摘要被签名。

`memory.remember` 回执先核对 `candidate.root == action.root`。先确认相同根的快照，再以 `action.id` 准备回执交易。根已变化时保留旧记录，禁止改绑。需要新证据时由用户重新执行相应操作。

| 独立复验材料 | `input` | `output` |
| --- | --- | --- |
| `memory.recall` | `{q}` | 原始 `recall` 对象 |
| `memory.prove` | `{q, includeProof:true}` | 含证明的原始 `recall` 对象 |
| `memory.remember` | `{text}` | `{changes}`，使用完整变化数组 |

先用 `GET /actions/receipt` 取得 `ToolReceipt`，再调用 `POST /receipts/verify`。只提供回执时明确说明核验范围。若原始输入输出不可用，不能从摘要重建原文或声称已核对原文。

### 6.3 ME-DA

已确认 ME Hub 操作可查询 `GET /actions/da`。省略 `height` 生成最多四个连续版本的批次。`prepared` 显示“已准备”，`not_found` 显示“该高度未找到”，仅 `verified` 显示“该高度已核验”，并展示付款人、区块、交易哈希和来源。DA 故障保留 Hub 结果。`signedTxHash` 与 `blobTxHash` 分开展示，保留无 `0x` 的原格式。客户端不调用命令行发布批次。

## 7. 客户端接口速查

下表中 `S` 表示顶层 `owner, agentId`。登录前的 `W` 允许两种地址格式。GET 使用 UTF-8 查询参数，POST 使用 JSON，响应没有 `data` 外层。`?` 表示可省略。`开发` 和 `平台` 标记用于隔离非正式客户端调用。

| 路由 | 入参 | 响应或用途 |
| --- | --- | --- |
| `GET /health` | 无 | `Health`，初始化能力 |
| `GET /identity` | `owner` | `Identity`，公开关联查询 |
| `POST /auth/me-pass/start` | W | `PassStart` |
| `POST /auth/me-pass/poll` | `authCode, pollToken` | `PassPoll`，批准后含 `login` |
| `GET /auth/me-pass/callback` | 平台回调参数 | 平台专用，客户端不调用 |
| `POST /dev/me-pass` | `authCode, decision` | 开发，模拟 `approve / cancel / mismatch` |
| `POST /auth/challenge` | W | `LoginChallenge` |
| `POST /auth/verify` | W + `nonce, signature` | `Login` |
| `GET /memory` | S + `version?` | `Memory`，当前或指定版本 |
| `GET /memory/diff` | S + `from?, to?` | `MemoryDiff` |
| `POST /notes` | S + `note` | `Memory` |
| `POST /agent/remember` | S + `text` | `Remembered` |
| `GET /recall` | S + `q, version?, includeProof?` | `Recall` |
| `POST /agent/run` | S + `q, includeProof?` | `recall, action` |
| `POST /verify` | S + `version, notes?, proof?` | `Verification` |
| `POST /rollback` | S + `version` | `Memory` |
| `POST /snapshots` | S | `Prepared` |
| `POST /actions` | S + `tool, summary, input, output` | `Action`，P2 外部上报 |
| `POST /actions/anchor` | S + `id` | `Prepared` |
| `POST /actions/verify` | S + `id` | `Action` |
| `GET /actions/receipt` | S + `id` | `ToolReceipt` |
| `POST /receipts/verify` | S + `receipt, input?, output?` | `Action` |
| `GET /actions/da` | S + `id, height?` | `DaEvidence` |
| `GET /operation` | S + `operationId` | `Prepared` 或 `Confirmation` |
| `POST /dev/send` | S + `operationId` | 开发，返回 `txHash` |
| `POST /confirm` | S + `operationId, txHash` | `Confirmation` |
| `GET /notes/export` | S | `index, pages[]` |
| `POST /backup` | S + `password` | `Backup` |
| `POST /import` | S + `password, backup, onConflict?` | `Memory` |

### 输入校验与序列化

- `agentId`、笔记 ID、标题、单个标签和关联 ID 为 1 至 120 个字符，`agentId` 禁止换行。普通编辑和查询按后端规则去首尾空白。正文和问题上限 32000。自然语言 `text` 为 1 至 32000，不能全为空白，保留提交原文。
- `version` 与 `height` 为正安全整数。`from` 允许 0。GET 的 `includeProof` 发送字符串 `true` 或 `false`，POST 发送布尔值。需要已签名版本的证明时，有草稿就显式选择历史版本。
- 哈希按 `0x` 加 64 个十六进制字符处理，DA 材料单独解析。时间保留原始字符串。核验用原始数据，不从 UI 文案拼装请求。
- 备份口令长度 1 至 1024，界面建议使用强口令。服务端请求体限制 32 MiB，导入时考虑完整 JSON 包装大小。大文件读取失败需给出可操作提示。

## 8. 建议工程拆分

首版建议 Flutter、Dart、Material 3、Riverpod、Dio 和 go_router。模型可采用 Freezed 与 json_serializable，签名材料额外保留原始 JSON。会话使用系统安全存储，普通偏好仅存非敏感配置。文件选择和分享在迁移阶段再引入。依赖版本在建工程时按实际 Flutter SDK 验证并锁定。

下表路径相对于拟建的 `apps/mobile/`。按行划分文件责任，公共路由与依赖注册统一由应用装配模块维护。业务模块通过 Repository 访问数据，Widget 不直接调用 Dio 或钱包。

| 路径 | 主要入口 | 责任 |
| --- | --- | --- |
| `pubspec.yaml`、`lib/main.dart`、`lib/app/` | `bootstrap()`、`createRouter()` | 启动、依赖装配、主题、路由守卫与底部导航 |
| `android/app/src/debug/` | 调试网络配置 | 模拟器与 USB 联调，隔离发布配置 |
| `lib/core/network/` | `ApiClient.request()`、`ApiFailure.fromResponse()` | 参数编码、限定认证目标、超时、取消、错误映射 |
| `lib/core/session/` | `CapabilityPolicy.fromHealth()`、`SessionStore.restore()` | 服务模式、会话、工作区切换与清理 |
| `lib/data/models/` | `fromJson()`、`toJson()` | 映射共享类型，处理联合类型和可空字段，保留证明原件 |
| `lib/data/repositories/` | `loadMemory()`、`diff()`、`verify()`、`getOperation()` | 按业务域封装第 7 节 HTTP 契约 |
| `lib/core/wallet/` | `WalletAdapter.signMessage()`、`sendTransaction()` | 隔离真实钱包和本地模拟发送，禁止隐式切换 |
| `lib/features/auth/` | `AuthController.startPass()`、`pollPass()`、`loginWithWallet()` | 登录、轮询终止、重新授权 |
| `lib/features/home/`、`lib/features/memory/` | `loadWorkspace()`、`saveNote()`、`remember()` | 工作副本、表单、候选快照、首页摘要 |
| `lib/features/recall/` | `search()`、`runAgent()`、`verifyHit()` | 只读检索、带操作回执的执行和单条核验 |
| `lib/features/history/` | `loadVersion()`、`compare()`、`restoreVersion()` | 历史缓存、差异与覆盖确认 |
| `lib/features/transaction/` | `prepare()`、`send()`、`confirm()`、`resume()` | 复用快照和回执交易状态机 |
| `lib/features/audit/` | `verifyAction()`、`verifyReceipt()`、`loadDaEvidence()` | 操作、签名和 DA 证据分开展示 |
| `lib/features/profile/`、`lib/features/backup/` | `loadIdentity()`、`exportNotes()`、`importBackup()` | 账户、环境、备份和冲突决策 |
| `lib/shared/widgets/` | `StatusBadge`、`HashView`、`DiffView` | 状态、长哈希、变化字段和通用错误呈现 |
| `test/`、`integration_test/` | 模型、状态机、页面与设备用例 | 固定响应覆盖边界，本地服务验证真实调用顺序 |

### 刷新与并发

- 当前工作副本、指定历史版本和检索结果分别持有状态。历史页请求不得覆盖编辑页数据。
- 写入、恢复、导入使用响应中的 `Memory` 或重新读取。使当前差异与旧检索结果失效，保留仍有意义的已签名历史内容，重新查询可信状态。
- 检索以最后一次提交为准。更换工作区时销毁旧请求上下文。表单写入、授权领取、钱包发送均防止并发重复调用。
- 网络超时后区分读取与有副作用的请求。读取可有限重试，写入结果未知时先查工作区或操作状态，避免生成重复笔记、回执及交易。

## 9. 数据保护、迁移与错误处理

### 9.1 数据保护

默认不落盘缓存私人笔记、问题、原话、证明或模型输出。关闭网络日志中的完整 URL、查询串、认证头、请求体和回调参数。检索 GET 可能携带私人问题，主动记录操作时优先使用 POST 并提示会生成回执。`pollToken` 不进入二维码、外部链接、日志或剪贴板。平台密钥仅在后端，客户端不索取助记词和私钥。

模型写入会发送本次原话与必要的笔记索引。分享单条证明会披露该条原文、标签、关联 ID 和时间。分享前列出即将包含的内容并允许取消。普通 Markdown 导出含明文，需与加密迁移入口分开。

### 9.2 导出和恢复

1. Markdown 导出按 `index` 和 `pages` 组织 `MEMORY.md` 与 `notes/<id>.md`。文件名校验并限制在选定目录内，防止路径越界，避免静默覆盖已有文件。
2. 加密备份由后端生成，保留原始 `Backup` 封装，包含已签名快照和已签名回执。提示未签名草稿不在备份中。口令不持久化。
3. 首次导入省略 `onConflict`。出现 `409 UNSAVED_CHANGES` 时说明本机与备份的影响，提供取消、保留本机冲突项、采用备份冲突项。分别对应不提交、`local`、`backup`。不预选覆盖方案。
4. 成功后刷新历史、草稿和回执。非冲突修改仍可能保留在草稿，需另行签名。失败时保留现状，不自动切换工作区或重试覆盖。

### 9.3 失败处理表

服务端错误体通常为 `{code,message}`。页面按 `code` 决策，未知错误显示简明说明和可复制的非敏感错误码。

| 错误 | 处理 |
| --- | --- |
| `INVALID_INPUT`、`INVALID_OWNER`、`INVALID_REQUEST` | 定位输入字段或文件体积，保留表单 |
| `AUTH_REQUIRED` | 清理失效会话并重登，不自动重放写请求 |
| `READ_ONLY`、`SAMPLE_ONLY`、`DEMO_ONLY` | 刷新能力和工作区，关闭不适用操作 |
| `UNKNOWN_VERSION`、`UNKNOWN_ACTION`、`UNKNOWN_OPERATION` | 核对原服务与工作区，确认是否临时链重启，禁止据此自动重发 |
| `UNCHANGED` | 刷新草稿，提示没有需要存证的变化 |
| `MODEL_REQUIRED`、`MODEL_UNAVAILABLE`、`INVALID_MEMORY_PLAN` | 保留输入，提供手工编辑或重试，不显示已保存 |
| `SNAPSHOT_REQUIRED`、`STALE_VERSION` | 核对回执根和当前根，先完成匹配快照，过期时同步最新版本后重新执行 |
| `PROOF_MISMATCH`、`TX_MISMATCH`、`BINDING_MISMATCH` | 停止操作，提示核对证明、交易或绑定，保留原数据 |
| `WORKSPACE_CHANGED`、`UNSAVED_CHANGES` | 保留编辑，重新读取差异，导入时交给用户选择冲突策略 |
| `DECRYPT_FAILED` | 提示检查文件和口令，不记录口令 |
| `ME_PASS_UNCONFIGURED`、`ME_PASS_UNAVAILABLE` | 区分未配置和平台暂不可用，钱包可用时允许切换 |
| `CHAIN_UNAVAILABLE`、`IDENTITY_UNAVAILABLE` | 显示对应能力暂不可用，不推断内容异常或未绑定 |
| `ME_TESTNET_REQUIRED`、`RECEIPT_REQUIRED` | 指明 DA 查询需要测试网已确认回执 |
| `DA_PAYMENT_REJECTED`、`DA_UNAVAILABLE` | 分别显示付款失败或证据暂不可取，保留 Hub 状态 |

## 10. 实施顺序与交付物

| 阶段 | 依赖 | 主要产出 | 退出条件 |
| --- | --- | --- | --- |
| A 工程与契约 | Flutter、Android SDK、后端可启动 | 工程、服务连接、模式策略、模型和错误映射 | 模拟器读取 Mock 工作区，切换服务不会串用旧会话 |
| B 只读页面 | A | 四个导航页、详情、关联、检索与历史 | 示例可浏览，公开 ME 样例可查看三版历史，无越权入口 |
| C 写入和版本 | A、B | 编辑、模型写入、差异、核验和恢复 | 本地修改可追踪，副本篡改告警，恢复不改变原链头 |
| D 交易与审计 | C | 共用交易控制器、回执、恢复记录 | 本地完成快照与回执两种确认，断线不重复广播 |
| E 授权与演示 | A 后可并行做沙盒，完整演示依赖 D | ME Pass 沙盒、只读真链复核、Android 演示包 | 授权分支和核心用例通过，环境与证据来源清晰 |
| F 真实接入与迁移 | D、E，另需平台与钱包支持 | 真机登录、真实签名适配、备份、导出、DA 回读 | 每项按实测证据验收，未获平台支持的能力保持关闭 |

优先推进 A 到 E。真实钱包能力调研可与 B、C 并行。独立适配器和功能开关允许暂时关闭外部平台入口。出现版本不兼容时保留未完成交易的恢复记录，禁止通过切换到模拟发送来掩盖错误。

## 11. 验收用例

以下均为待执行用例。记录每次测试使用的提交、设备、后端命令、环境标签、前置数据、实际结果和脱敏截图。以独立工作区或重启后的临时服务隔离破坏性用例。

| 编号 | 环境与操作 | 预期结果 |
| --- | --- | --- |
| T01 | Mock 启动，浏览四个入口、历史 v1 和检索 | 全程显示示例，只请求四个 GET，无签名入口 |
| T02 | `dev` 重启后重新连接；模拟旧请求晚到 | 使用新 `demoOwner`，旧数据不覆盖新工作区 |
| T03 | `dev` 新增笔记，更新时先省略标签再传空数组 | 第一次保留标签，第二次清空，`dirty=true` |
| T04 | `dev` 从初始 v2 核验原版与仅追加一个空格的副本 | 分别返回 `current`、`mismatch`，重新读取原件未变 |
| T05 | `dev` 从初始 v2 恢复 v1，再准备、发送、确认快照 | 恢复后 `head=2`、`dirty=true`、`restoredFrom=1`，确认后出现 v3，旧版仍可核验 |
| T06 | `dev` 无草稿时执行 `/agent/run`，锚定并核验操作 | 先见本地回执，确认后 `/actions/verify` 返回 `verified` |
| T07 | 在有草稿时显式检索已签名版并请求证明 | 命中有来源版本，单条核验只提交一条笔记，篡改后核验失败 |
| T08 | 模型可用，依次输入长期偏好、临时例子、偏好更正 | 对照原话检查 `saved / unchanged` 和变化范围，记录模型偏差；更正不应改动无关偏好 |
| T09 | `dev:pass` 每次重新申请，分别测试等待、批准、取消、地址不符、过期 | 仅批准进入工作区，领取一次后停止轮询，其他分支无私人数据 |
| T10 | 钱包拒签、广播后丢失确认响应、重启后恢复，模拟 `pending` | 拒签保留草稿，确认使用同一哈希，钱包发送次数不增加 |
| T11 | 快照准备后继续编辑，再确认原交易 | 仅签名时对应的内容进入快照，后续修改留在草稿 |
| T12 | `dev:me` 对比 v1 与 v2、v1 与 v3，复核回执 | v1 到 v3 内容无变化，根不同，`restoredFrom=1`，无登录、编辑和签名入口 |
| T13 | 模拟链不可用、模型失败、授权失效、HTTP 超时 | 区分不可用和内容不符，保留表单，不自动重复写入 |
| T14 | 小屏、大字号、长正文、键盘、深浅主题和长交易哈希 | 截图检查无按钮遮挡、不可访问内容或错误截断，状态无需仅靠颜色辨认 |
| T15 | P1 在独立设备复核回执，随后改动原始输出 | 原件匹配，改动被识别。未提供原文时仅声明回执核验范围 |
| T16 | P1 导入错误口令和冲突备份，分别取消、选本机、选备份 | 首次冲突不写入，两个选择只解决冲突项，非冲突编辑保留 |
| T17 | P1 用已确认 Hub 回执查询 DA，覆盖未传高度、指定未命中高度和匹配证据 | 三种结果分别显示，只有匹配成功才出现发布证明。缺少真实成功样本时标记仅模拟覆盖 |
| T18 | P1 真实设备验证平台拉起、钱包挑战、指定链交易与确认 | 分别记录授权、身份查询、交易哈希及链上复核结果。平台许可和实际发送授权齐备后执行 |

工程建立后在 `apps/mobile` 运行 `flutter analyze`、`flutter test`，再用 `flutter test integration_test` 验证已配置设备上的联调场景。演示包可用 `flutter build apk --debug` 构建，安装后按 T01、T04、T05、T06、T09、T12 再走一轮。调试包仅供演示，发布配置另行验收。

## 12. 比赛演示脚本与未决事项

### 主演示

1. 启动 `npm run dev:pass -- --magpie`，先标明本地临时链与沙盒授权。读取本轮地址，批准登录。记下当前版本 `N`，不假定新环境是空库。
2. 输入“我写代码默认使用 TypeScript。我的常用时区是新加坡时间。”检查提取内容后确认快照，记录实际版本 `A`。
3. 输入“以后我的默认编程语言改成 Rust。”对比草稿与 `A`，确认时区保持不变，签名得到版本 `B`。
4. 执行带证明的回忆，展示版本 `B` 与命中理由。锚定本次操作后复验，再展示一份只改动正文的副本触发告警。
5. 恢复 `A` 并展示链头仍为 `B`，重新签名得到新版本。回到时间轴说明 `B` 仍然保留。
6. 切换 `dev:me` 并重新读取健康信息。明确展示另一套公开样例的 v1、v2、v3 和真实 ME Hub 证据，不把它们归到刚才的本地交易名下。

模型不可用时可在当前可写工作区改用手工笔记，注明模型提取未展示。如需重启为 `dev:pass`，临时链会重建，须重新读取地址、登录并从第一步开始。ME 网络不可用时保留本地演示并标记真链复核未完成。

### 发布前需落实

| 未决事项 | 影响 | 当前处理 |
| --- | --- | --- |
| 获批 ME Pass 应用支持的移动端授权入口及 HTTPS 回调 | 正式登录 | 沙盒隔离验证，真实入口暂不承诺 |
| 钱包能否执行 `personal_sign` 和指定 EVM 交易 | 真实登录与签名 | 两项独立适配和验收，不由 ME ID 关联推断支持 |
| 手机脱离电脑后如何安全访问私人后端 | 独立部署与数据可用性 | 首版限定模拟器或 USB 联调，发布前确定部署方案 |
| 公开样例是否有可复验的 DA 成功高度 | DA 成功态演示 | 以实际返回的 `verified` 及 `publication` 为准 |
| Flutter SDK、钱包插件、Android 最低版本及发布签名 | 依赖兼容与正式打包 | 工程初始化前核对本机工具链，真实平台选型后再锁定 |
