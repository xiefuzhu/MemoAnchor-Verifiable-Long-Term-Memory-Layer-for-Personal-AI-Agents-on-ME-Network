# MemoAnchor 个人 Agent 接口

[ME Pass 授权联调](ME-Pass.zh-CN.md) · [OpenAPI 3.1](openapi.json) · [共享类型](../packages/schema/index.ts) · [HTTP 路由](../apps/api/src/server.ts)

## Flutter 联调

从 `main` 拉取，使用 Node.js 24.12+。在仓库根目录执行以下命令。`npm ci` 只需在首次安装或依赖变化时运行，保留可选依赖以便启动 Anvil。

```bash
cd apps/api
npm ci
npm run dev
```

启动后先读 [GET /health](http://127.0.0.1:8787/health)，从 `demoOwner` 和 `agentId` 取得工作区。`dev` 每次启动都换地址，勿固定示例地址。它会在独立本地 EVM 上部署合约，用虚构的个人笔记生成两版快照、一条已签名的检索回执。关闭后丢弃本轮数据。

| 命令 | /health.mode | 适用范围 | 签名方式 |
| --- | --- | --- | --- |
| `npm run dev` | `local` | 本地文本检索，未启用模型写入 | 演示地址免登录，使用 `/dev/send` |
| `npm run dev:magpie` | `local` | 检索和记忆提取调用本机 `127.0.0.1:3425/v1` 的 `zhipu/glm-5.3-flash` | 同上 |
| `npm run dev:pass` | `local` | 独立 ME Pass 模拟平台，`mePass=sandbox` | 演示地址也需要先登录，见[授权流程](ME-Pass.zh-CN.md) |
| `npm run dev:me` | `me` | 免钱包，读取已上链的公开虚构样例，实时查询 ME | `readOnly=true`，不签名 |
| `npm start` | `me` | ME 测试网，SQLite 持久化，可配置 ME Pass | 钱包或平台登录，交易由钱包签名，无 `/dev/*` |
| `npm run mock` | `mock` | 仅 `/health`、`/memory`、`/recall`、`/identity` 四个固定 GET 示例 | 不签名，所有状态均为示意 |

一次启动一种模式。电脑访问 `http://127.0.0.1:8787`，[Android 官方模拟器](https://developer.android.com/studio/run/emulator-networking-address) 用 `http://10.0.2.2:8787`，Android USB 真机可先在电脑执行 `adb reverse tcp:8787 tcp:8787` 后用回环地址。可用 `PORT` 换端口。服务仅监听电脑回环地址。

下文 `S` 表示顶层字段 `owner`（0x 开头的 EVM 地址）和 `agentId`（建议 `personal`）。GET 用 UTF-8 查询参数，POST 用 `application/json`，无 `data` 外层。版本是正整数，时间为 UTC ISO 8601。哈希、地址和交易数据保留 0x 前缀。

想先验证完整调用链，可在 `apps/api` 执行 `npm run demo`。若本机已启动 Magpie，用 `npm run demo -- --magpie`。命令自建临时链和随机端口，完成检索、单条核验、改动告警、签名及回执验证后退出，不占用 8787。要复现自然语言写入、改口、签名、核验和恢复全过程，启动本机 Magpie 后执行 `npm run demo:remember`。该脚本使用虚构语句和独立本地链，不消耗测试 MEC。加 `-- --pass` 可同时演示本机模拟的 ME Pass 授权。

### 真链演示 · 无需钱包

在 `apps/api` 运行 `npm run dev:me`。先读 `GET /health`，用返回的 `demoOwner` 和 `agentId` 请求 `GET /memory`。`mode=me` 且 `readOnly=true` 表示只读测试网样例，隐藏登录、编辑、签名和回滚入口。常规 `npm start` 仍然要求工作区授权。只读服务使用独立的内存库和[公开虚构数据](../contracts/evidence/me-personal.json)，不打开本机私人数据库。

| 实际存证 | ME Hub 区块和交易 | 实付测试 MEC |
| --- | --- | --- |
| 首版快照 v1 | [5808608](https://beta-hub-1317.explorer-testnet.me/cosmos/tx/v1beta1/txs/7EFE317D5FD4F235E47AF21940733E567C7927F35AE08503C7A13114080D9B2C) | 0.0000931 |
| 偏好更新 v2 | [5808610](https://beta-hub-1317.explorer-testnet.me/cosmos/tx/v1beta1/txs/85AB3208BC9F1DCE5E271150B7797A78D9AE6DF741A632A4750980F68DDD1803) | 0.00007601 |
| 从 v1 恢复为 v3 | [5808613](https://beta-hub-1317.explorer-testnet.me/cosmos/tx/v1beta1/txs/0B8D110B7AADE3DE98801CFFFAE0DD86D8F4D4C78FCE2A51F5C0FD1F41B5342A) | 0.00007601 |
| v3 的 memory.prove 回执 | [5808617](https://beta-hub-1317.explorer-testnet.me/cosmos/tx/v1beta1/txs/86F6D68E293A75E85980C0C1B7A281A7CD030412F67527FA838C622F20FAAB76) | 0.00005369 |

四笔净费用合计 `0.00029881` 测试 MEC。合约仅记录记忆根和操作摘要。为便于第三方复验，仓库另附这次虚构样例的原文、盐和证明。请勿将私人工作区材料提交到仓库。演示签名方是项目测试钱包，未关联 ME ID。

1. 读取 `GET /memory` 及 `?version=1`、`?version=2`，或直接调用 `GET /memory/diff` 并传 `from=1&to=2`，比较“出行偏好”。v3 恢复了 v1 的笔记，版本、父根与操作 ID 仍然独立。
2. 只读模式可调用 `POST /verify`、`POST /actions/verify` 和 `POST /receipts/verify`。在 OpenAPI 的 `/verify` 选择真实样例，原文应通过，给 `notes[0].body` 追加一个空格应返回 `mismatch`。在 `/receipts/verify` 修改 `output` 也会失败。其他 POST 请求返回 `405 READ_ONLY`。
3. 运行 `npm run me:personal` 可不启动服务独立核对三次锚定、单条 Merkle 证明、操作输入输出、事件及 ME Hub 费用，并用只读 `eth_call` 验证过期根不能用于新操作。该命令不会再调用模型或广播交易。记录中的模型名称是本次运行配置，链上签名证明的是对应输入和输出的摘要。

### ME-DA 批次与回读

上面的四笔交易在 ME Hub 确认。ME-DA 是独立网络，不能根据 Hub 交易成功或余额判断 DA 发布状态。使用已确认的 ME Hub 操作回执，前端可请求 `GET /actions/da`，传 `S + id + height?`。后端复查签名、链上事件与版本根，从该回执使用的版本往前取最多四个连续版本。返回 `{status,fromVersion,toVersion,packet,height?,publication?}`，不发送交易。

| 状态 | 界面含义 |
| --- | --- |
| `prepared` | 未传高度，仅生成批次。展示“已准备”，不可显示 DA 已发布 |
| `not_found` | 指定高度没有该批次的成功付款记录。只代表此高度 |
| `verified` | 同一交易位置的原始数据、命名空间、承诺、付款及执行事件匹配。用 `publication` 展示真实付款人、区块、交易哈希和来源 |

`packet` 中的 `data,namespace,commitment` 为 Base64，`sha256` 为不带前缀的十六进制。`signedTxHash` 是内部付款哈希，`blobTxHash` 是带数据的完整交易哈希。两者均为 ME-DA 十六进制哈希，不加 `0x`。回读可识别由其他付款人发布的完全相同的批次，Hub 操作所有者由原回执确定。

命令行在 `apps/api` 运行，以下提交命令仅针对项目公开的三版示例。

| 操作 | 命令 | 实际结果 |
| --- | --- | --- |
| 准备批次 | `npm run me:da` | 先复核四笔 Hub 存证，再写入 `.local/personal-da-packet.json` 并查询 DA 账户。此命令不签名、不广播 |
| 核对费用 | 同上，账户已有 `udmec` 时 | 模拟 Cosmos 付款，得到 `.local/personal-da-request.json`，含 `fee` 和 Base64 编码的 `signDoc` |
| 提交已签名批次 | `npm run me:da -- --submit` | 只接受该批次和当前序号的外部签名。交易被节点接收后继续等待区块，不把接收消息当作发布证明 |
| 断线恢复 | `npm run me:da -- --resume` | 优先用付款哈希定位区块，索引不可用时从本机记录的高度继续查找，不重复发送 |
| 独立复查 | `npm run me:da -- --height <区块高度>` | 从 ME-DA 读取该高度的区块和执行结果，核验批次、付款消息与事件。只有匹配时写入 `.local/personal-da-verified.json` |

可用 `npm run me:da -- --inspect 487D7BE63ACD25066EEADDD20EB0ADBD6B2594816868F9B2895F929039092D53` 复验[公开测试区块 2436221](https://beta-da-26657.explorer-testnet.me/block?height=2436221) 中一笔其他应用的 57 分片交易。该命令只核对读取器，不生成项目发布凭据。将这个高度传给项目样例接口应得到 `not_found`。如果网络连接超时，在 Git Bash 可用 IPv4 优先重试这条只读命令。

```bash
NODE_OPTIONS=--dns-result-order=ipv4first npm run me:da -- --inspect 487D7BE63ACD25066EEADDD20EB0ADBD6B2594816868F9B2895F929039092D53
```

发送交易后若超时，改用 `npm run me:da -- --resume` 继续核验已有付款，不要再次签名。

当前批次为 349 字节，包含格式标识、Hub 链 ID、合约和钱包地址、Agent 键、版本号、三组记忆根和交易哈希，以及一组操作摘要和交易哈希。无笔记、提示词、模型回答、盐或 ME ID。承诺为 `Cc1fT1bmW1uXh1RwAWFA6SYTC5e0iSa4AuwC4xj/mmQ=`。生成承诺只说明批次已准备好。

本样例的 DA 付款地址由公开的 Hub 签名恢复公钥，再按 Cosmos 格式派生。水龙头需要选 [DA](https://www.mec.me/en-US/faucet)，费用单位为 `udmec`。项目维护者在链 ID `me-da` 下使用 Cosmos `SIGN_MODE_DIRECT` 对解码后的 SignDoc 签名，把 64 字节 `r || s` 写成带 `0x` 的十六进制串，放入 `.local/personal-da-signature.hex`。签名文件仅留本机。其他人复查不需要钱包或签名。

### 第一轮本地联调

以下步骤使用 `npm run dev` 或 `npm run dev:magpie`。

1. `GET /memory?owner=…&agentId=personal` 取当前视图，再加 `&version=1` 取历史视图。快照按版本降序，历史视图保留时间轴和操作列表。
2. `POST /verify` 传 `S + version:2`。复制 v2 的 `notes`，只改一处正文或关联，再将完整副本一起提交。应分别得到 `current` 和 `mismatch`，原件不变。
3. `POST /rollback` 传 `S + version:1`。现在 `dirty=true`、`restoredFrom=1`，链上 `head` 仍为 2。此操作替换本机草稿。
4. `POST /snapshots` 传 S，保存返回的 `operationId`。向 `POST /dev/send` 传 `S + operationId` 得到 `txHash`。向 `POST /confirm` 传 `S + operationId + txHash`。确认后再读 `/memory`，出现 v3，v1 和 v2 仍可核验。
5. `POST /agent/run` 传 `S + q`，例如“我出行时的交通偏好”。收到 `recall` 和 `action`。向 `POST /actions/anchor` 传 `S + id`，其中 `id=action.id`，复用第 4 步发送及确认。`POST /actions/verify` 传 `S + id`，预期 `verified`。

### 记忆与检索

| 接口 | 输入 | 结果 |
| --- | --- | --- |
| `GET /health` | 无 | `mode, chainId, registry, agentId, recall, demoOwner?, readOnly?, mePass?` |
| `GET /memory` | S + `version?` | `Memory`，含 `head, version, dirty, restoredFrom, notes, snapshots, actions, candidate?` |
| `GET /memory/diff` | S + `from?, to?` | `{from,to,changes}`，对比签名版本或当前草稿 |
| `POST /agent/remember` | S + `text` | `{outcome,changes,action,candidate?}`，从当前用户原话中提取个人笔记 |
| `POST /notes` | S + `note:{title,body,id?,tags?,links?}` | `Memory`。省略 ID 新增，传现有 ID 更新。省略标签或关联保留原值，空数组清空 |
| `GET /recall` | S + `q, version?, includeProof?` | `{mode,hits:[{note,version,reason}]}`，只读 |
| `POST /agent/run` | S + `q, includeProof?` | 执行 `memory.recall` 或 `memory.prove`，返回 `{recall,action}` |
| `GET /notes/export` | S | `{index,pages:[{id,markdown}]}`，对应 `MEMORY.md` 与 `notes/<id>.md`，含正向和反向关联 |
| `POST /snapshots` | S | `Prepared`，无变化时返回 `409 UNCHANGED` |
| `POST /verify` | S + `version, notes?, proof?` | `{status,version,root,computedRoot,head,changes?}`。省略笔记时检查该版存档 |
| `POST /rollback` | S + `version` | 校验历史版本，恢复为工作副本，返回 `Memory` |

笔记含 `id,title,body,tags,links,updatedAt`。模型写入的笔记还带有 `origin:"agent"`，缺省表示手工笔记。验证、导入和透传时保留原字段，缺省时不要补 `null`。`links` 指向同一工作区中的笔记 ID。核验时提交该版的完整笔记数组，保留原始空白、时间、标签和关联顺序。笔记展示顺序不影响 Merkle Root。

`head` 是链上最高版本，无法读取时为 `null`。`version` 是选中版本或草稿基于的版本，新工作区为 0。`dirty=true` 表示本地有修改，命中草稿时 `hits[].version=null`。停止编辑默认 30 秒后自动整理本机检索索引，并形成 `candidate:{version,root,createdAt}`。手动存证或 Agent 执行会提前固定候选根。候选没有交易哈希，不能显示为已上链。签名期间继续编辑，确认只提交签名对应的版本，后续修改保留为草稿。

`recall=text` 在本机对标题、标签和正文分词，使用稀疏 TF-IDF 向量排序。索引按记忆根复用，保存在内存中。`recall=model` 的检索请求只发送问题、笔记标题、标签、ID、关联及各笔记匹配到的提问词，正文按命中 ID 在本机取回。模型失败返回 `502 MODEL_UNAVAILABLE`，无匹配则正常返回 `hits:[]`。真实查询可能含敏感内容，建议优先通过 POST 调用并避免记录请求体。

### 从一句话记住长期偏好

当 `/health` 返回 `recall=model` 且工作区可写时，把用户希望记住的一段原话发送到 `POST /agent/remember`。检索入口 `/agent/run` 不写笔记。模型收到本次完整 `text`（1 到 32000 字符）及旧笔记的 ID、标题、标签、可编辑标记。后端不发送旧笔记正文。不要把凭据、密钥或整段私密对话传给模型。

| 操作 | 预期体验 |
| --- | --- |
| 传 `text="我写代码默认使用 TypeScript。我的常用时区是新加坡时间。"` | 在新工作区提取两条偏好，`outcome=saved`，展示 `changes` 并刷新 `GET /memory` |
| 按正常快照流程签名后，传 `text="今天的临时例子用 Python 就好，不要改变我的偏好。"` | 预期 `outcome=unchanged`，`changes=[]`、`action=null`，无新草稿或签名请求 |
| 传 `text="以后我的默认编程语言改成 Rust。"` | 预期只更新编程语言笔记，保留原 ID 和时区。提交前可用 `GET /memory/diff` 对比 |

模型根据语义选择要记住的事实，`body` 必须能逐字定位回本次输入。标题和标签由模型归纳。提取可能遗漏或误判，用户可通过 `POST /notes` 手动修正。手工笔记和手工接管的笔记不能再被模型原地改写。模型没有删除、签名或发送交易的权限。

写入成功会立即保存本地草稿和 `memory.remember` 回执，`candidate.root` 等于 `action.root`。需要存证时，先确认同一根的快照，再将 `action.id` 传给 `POST /actions/anchor` 并确认交易。如果继续编辑导致候选根改变，旧回执仍留在本地，不能改绑新根。要独立复验输入输出，向 `POST /receipts/verify` 传 `S + receipt + input:{text} + output:{changes}`，保留请求原文及响应中的完整变化数组。回执本身只保存输入输出的加盐摘要。原话中的事实片段会进入本地笔记。

### 对比版本与定位改动

`GET /memory/diff` 需要 `S`，不会生成新快照。两个端点分别返回 `{version,root,status,restoredFrom}`。有草稿时，`to.version=null`、`status=draft`，尚无候选根时 `root=null`。签名版本按各自证据返回 `current / historical / mismatch / unavailable`。状态异常时仍可查看差异，不能据此展示已验证。

| 参数 | 对比范围 |
| --- | --- |
| 省略 `from,to` | 有草稿时比较最新签名版与草稿，否则比较最近两版。首版的前一版是空集 |
| `to=2` | v1 到 v2，显式 `to` 只接受已签名的正整数版本 |
| `from=0` | 从空集（`status=empty`）查看目前全部笔记 |
| `from=1&to=3` | 指定两个已存版本。ME 公开样例中 v3 恢复 v1，`changes=[]`、`to.restoredFrom=1`，两版根仍不同 |

`changes[]` 每项含 `{id,kind,before,after,fields}`，按笔记 ID 匹配。`kind` 可为 `added / updated / removed`，不存在的一侧是 `null`，其余是完整笔记。`fields` 列出变化字段，例如 `["body","updatedAt"]`。只调整笔记的展示顺序不会产生变化。

`POST /verify` 传入完整副本时，如副本与已核验的存档不符且笔记 ID 唯一，`status=mismatch` 附带从存档到副本的 `changes`。仅凭副本无法可信定位时只返回核验状态。公开单条证明永远不返回存档的其他笔记。

### 只核验一条笔记

在 `GET /recall` 增加 `includeProof=true`，或在 `POST /agent/run` 传布尔值 `includeProof:true`。每条命中会多出 `proof:{root,operationId,txHash,salt,leafIndex,siblings}`。只支持已签名版本。有草稿时，可用 GET 显式指定上次已签名的 `version`。

把选定的 `note`、`proof` 和 `version` 连同 S 交给另一台使用同一网络和合约的设备。该设备可直接 `POST /verify`，提交 `{owner,agentId,version,notes:[note],proof}`，无需登录或导入本地数据库。验证器检查 Merkle 路径、链上版本根及签名交易。只证明这条内容包含在相应版本中，无法据此断言信息本身真实。证明中无其他笔记正文，选中笔记的标题、标签、关联 ID 和更新时间仍随原文披露。

### 回执和交易

| 接口 | 输入 | 结果 |
| --- | --- | --- |
| `POST /actions` | S + `tool, summary, input, output` | 外部上报 `Action`，标记 `source=reported` |
| `POST /actions/anchor` | S + `id` | `Prepared`，只可绑定实际使用的已确认当前根 |
| `POST /actions/verify` | S + `id` | `Action`，从本机获取记录并核验 |
| `GET /actions/receipt` | S + `id` | `ToolReceipt`，含 `inputHash, outputHash, salt, digest, txHash` |
| `POST /receipts/verify` | S + `receipt, input?, output?` | `Action`，可在无原始数据库的设备上核验，提供原文时另核对输入或输出 |
| `GET /operation` | S + `operationId` | 发送前返回 `Prepared`，登记交易后返回 `Confirmation` |
| `POST /dev/send` | S + `operationId` | `{txHash}`，只限本地临时钱包 |
| `POST /confirm` | S + `operationId, txHash` | `{status,operationId,txHash}`，`pending` 时稍后用同一哈希重试，`confirmed` 后刷新 |

`source=agent` 表示后端实际执行。普通检索回执的输入为 `{q}`，`memory.prove` 为 `{q,includeProof:true}`，输出为返回的 `recall` 对象。外部上报只证明钱包为对应摘要签名，无法证明外部工具实际执行。输入和输出只保存带盐哈希，`tool`、`summary` 会保存在本机并随回执导出。已验证操作只证明当时对应的版本，之后更新记忆不影响原回执。

`Prepared` 包含 `kind, chainId, registry, operationId, version, root, digest?, tx`。ME 模式核对当前链、合约和地址后，交由钱包发送原样的 `tx:{from,to,data,value:"0x0"}`，再调用 `/confirm`。合约 `append` 锚定根，`approve` 记录与当前根关联的操作摘要。后端校验交易发送方、调用数据、目标合约、回执与事件。断线恢复时先查 `/operation`。钱包已广播但未上报时，仍需从钱包取得原交易哈希，不要重复发送。

### ME 身份与迁移

`npm start` 读取 `apps/api/.env`。首次使用可在 Git Bash 运行 `MEMO_ENV=.env.example npm start`，使用仓库公开的 ME 测试网配置。可通过 `MODEL_BASE_URL`、`MODEL_NAME`、`MODEL_API_KEY` 设置兼容网关，默认文本检索。持久化文件位于 `apps/api/.local/personal-<chainId>-<registry>.sqlite`。本地库包含笔记原文，迁移包单独加密。ME RPC 短暂中断时，已授权会话仍可读取和编辑本地笔记，此时 `head=null`，未完成链上复核的历史版本标记为 `unavailable`。恢复网络后可继续准备交易。换设备需要导入备份，链上摘要无法还原正文。

| 接口 | 输入 | 结果 |
| --- | --- | --- |
| `GET /identity` | `owner` 可用 `me1…` 或 `0x…` | `{address,meAddress,status,via?}`，公开查询 |
| `POST /auth/challenge` | S，owner 可传 `me1…` 或 `0x…` | `{owner,agentId,meAddress,chainId,registry,nonce,message,expiresAt,request}`，五分钟一次性挑战 |
| `POST /auth/verify` | S + `nonce,signature`，owner 同上 | `{owner,agentId,token,expiresAt,identity,authMethod}` |
| `POST /auth/me-pass/start` | S，owner 同上 | 申请单次授权码，返回私有 `pollToken` 和过期时间 |
| `GET /auth/me-pass/callback` | 仅 ME 平台回调 | 平台令牌仅由后端处理 |
| `POST /auth/me-pass/poll` | `authCode,pollToken` | [领取受限会话](ME-Pass.zh-CN.md)，成功状态为 `approved` |
| `POST /dev/me-pass` | `authCode,decision` | 仅在 `dev:pass` 模拟用户授权决定 |
| `POST /backup` | S + `password` | `Backup`，scrypt + AES-256-GCM，导出已签名快照和已签名回执 |
| `POST /import` | S + `password,backup,onConflict?` | `Memory`，验证所有权、网络、版本连续性、最新根和回执后写入 |

常规 `npm start` 公开 `/health`、`/identity`、钱包和 ME Pass 登录接口，以及仅核验自带材料的 `/receipts/verify` 和附带 `proof` 的 `/verify`。整版核验依然需要登录。钱包路径的 `request` 是 `{method:"personal_sign",params:[原文的 UTF-8 十六进制,规范化 0x 地址]}`。核对地址和网络后交给支持该方法的钱包，不要再次编码、预先哈希或改变换行。提交 65 字节的十六进制签名。登录响应的 `authMethod` 区分 `personal_sign` 与 `me_pass`，后续都用响应中的 `0x` 地址。其余接口携带 `Authorization: Bearer <token>`，有效期 8 小时，限该地址和 Agent，服务重启后重新登录。不要提交私钥或助记词。

`linked` 表示从 ME Hub 查到主账户 `main` 或子账户 `sub` 关联，`unlinked` 表示未关联，`unavailable` 表示服务不可查。首次以已关联地址登录后，本地保存绑定摘要，后续快照将其纳入根。已有绑定的工作区需要匹配的 ME ID。未绑定的钱包可使用地址登录，只显示钱包已验证。关联查询不会发起 ME ID 注册或子账户绑定交易。

导入更新的历史时，另一设备新增或修改的笔记写入已确认版本，本机未冲突的编辑保留在草稿。两端改了同一条笔记、关联目标被另一端移除或本机正在回滚时，首次导入返回 `409 UNSAVED_CHANGES` 并保留原状。此时再指定 `onConflict:"local"` 或 `"backup"` 解决冲突。遇到缺失的关联目标时，`local` 保留本机的目标笔记，`backup` 去掉失效的关联。未冲突的本机修改仍保留，新的草稿需要重新签名。不要默认替用户选择。

### 状态和异常

| 返回 | 客户端处理 |
| --- | --- |
| `current / historical` | 当前或历史内容匹配。仅 `mode=me` 时展示 ME 网络名称 |
| `local / verified` | 本机回执或已核验签名回执。核验与执行来源分别展示 |
| `mismatch / unavailable` | 内容不符时告警。网络暂时不可用时提示重试 |
| `405 READ_ONLY / 403 SAMPLE_ONLY` | 当前是公开只读样例，使用 `/health` 指定的工作区。需要编辑时切换本地模式 |
| `400 INVALID_INPUT`、`401 AUTH_REQUIRED` | 检查字段，或重新取得钱包登录挑战 |
| `404 UNKNOWN_VERSION / UNKNOWN_ACTION / UNKNOWN_OPERATION` | 当前设备没有该记录，检查工作区及导入状态 |
| `409 MODEL_REQUIRED` | 当前没有配置模型，可改用 `POST /notes` 手工保存 |
| `502 MODEL_UNAVAILABLE / INVALID_MEMORY_PLAN` | 模型调用失败或提取结果不满足原文与编辑范围约束，未写入，保留用户输入 |
| `409 SNAPSHOT_REQUIRED / STALE_VERSION` | 先确认本次操作对应的快照。根已过期时拉取最新备份并重新执行操作 |
| `409 PROOF_MISMATCH / TX_MISMATCH / BINDING_MISMATCH` | 保留现有数据，核对证明、钱包或交易，不显示成功 |
| `409 UNSAVED_CHANGES / WORKSPACE_CHANGED` | 本地有草稿或编辑冲突，先刷新和保留本地修改 |
| `422 DECRYPT_FAILED` | 核对备份文件与密码 |
| `409 DA_PAYMENT_REJECTED` | 找到匹配的 DA 交易，但执行失败，不能标记为已发布 |
| `409 ME_TESTNET_REQUIRED / RECEIPT_REQUIRED` | DA 批次需要 ME Hub 测试网上已确认的操作回执 |
| `503 ME_PASS_UNCONFIGURED / ME_PASS_UNAVAILABLE` | 区分缺少应用配置与上游调用失败。可切换到钱包签名登录 |
| `503 DA_UNAVAILABLE` | 当前无法取得可信区块和付款证据，保留已有 Hub 状态 |
| `503 CHAIN_UNAVAILABLE / IDENTITY_UNAVAILABLE` | 等待对应网络恢复后重试 |

真实服务错误统一返回 `{code,message}`。`npm run me:proof` 只读复核已部署合约与连通性存证。`MEMO_ENV=.env.example npm run me:simulate` 在一次 `eth_call` 内模拟两次追加和新旧版本操作，不会产生个人链上交易。
