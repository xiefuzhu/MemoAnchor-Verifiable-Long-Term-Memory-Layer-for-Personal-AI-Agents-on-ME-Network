# MemoAnchor ｜会议笔记接入

前端只需要一个「整理会议」入口。用户贴上带发言人的文字，几秒后看到纪要、待办和来源。保存私有笔记不弹确认框。需要改动时，笔记旁边有「撤销」和「查看原话」。

## 接手版本

统一从 `main` 同步后端、共享接口和联调样本。双模型复核和跨会议记忆都已合入。已有前端分支的同学先保存改动，留在自己的分支执行下面的命令。

```bash
git fetch origin
git merge origin/main
```

直接使用 `main` 的同学在仓库根目录执行 `git switch main` 和 `git pull --ff-only origin main` 即可。同步后从仓库根目录启动后端。

```bash
cd apps/api
npm ci
npm run dev:magpie
```

需要 Node.js 24.12+。本机 Magpie 的 `http://127.0.0.1:3425/v1` 需能调用 `zhipu/glm-5.3-flash` 和 `zhipu/glm-5.4`，如有鉴权，在本机环境配置 `MAGPIE_API_KEY`。启动后访问 [健康检查](http://127.0.0.1:8787/health)，应看到 `modelConfigured: true`、`reviewModel` 及本次的 `demoOwner`。另开终端，在你自己的前端目录启动本地 Vite，默认允许 `localhost:5173` 与 `127.0.0.1:5173`。没有网关时可直接读取 [五场会议响应样本](../fixtures/notes/meetings.json) 排版，页面标注「示例」。

这个命令使用临时 Anvil 和内存库，重启会清空本次演示。已有 ME 配置和两个模型的持久服务用 `npm start`，客户端传入已连接的 EVM 地址。持久服务在本机 SQLite 存储笔记，读取会校验已配置的链。别把临时演示用作正式资料库。

## 接一个按钮

[客户端](../packages/meeting-client/index.ts) 只用浏览器原生 API。示例导入路径按前端文件位置调整。从 `apps/web/src` 下的文件调用时可用下面的路径。

```ts
import { meetingClient } from '../../../packages/meeting-client/index.ts'

// 每个项目传入稳定的 agentId。同一项目跨会议沿用，切换账户后重建客户端。
const client = await meetingClient({ agentId: 'weekly-retail' })
// 持久环境使用 meetingClient({ agentId, owner: connectedAddress })
const job = await client.meet(transcript, {
  title,
  onProgress: ({ jobId, stage }) => {
    sessionStorage.setItem('meeting-job', jobId)
    showStatus(stage === 'extract' ? '正在整理纪要' : '正在复核与更新笔记')
  }
})
const { result, notes } = job
showMinutes(result.decisions, result.actions)
showUpdates(notes.saved, notes.pending)
showOpenItems(notes.reminders)
```

`transcript` 支持每行一句的「发言人：内容」或已有的 `Meeting` 对象。已有转写行号时优先传对象，可保留原始来源。相同内容和标题默认复用上次任务。导入两场内容完全一样的独立会议时传入各自稳定的 `meetingId`。项目或账户切换时也要切换缓存的任务 ID。

| 什么时候 | 默认呈现 | 操作 |
| --- | --- | --- |
| 任务完成 | 一份纪要。`notes.saved` 只显示变化，例如「记住 1 项 · 可撤销」 | `await client.undo(item)` 后刷新 `client.notes()` |
| 有历史待办 | 用 `notes.reminders` 显示完整未结清单，按 `id` 去重 | 不再把旧任务加入本场行动项。回到页面用 `client.notes()` 读取最新状态 |
| 仍有争议 | `notes.pending` 只在相关卡片显示「待核对」，旧安排继续有效 | 点开看原话。用户决定采纳后才调用 `client.save(suggestion, job.extractionId)` |
| 来源与更正 | `await client.page(id)` 的 `history` 按时间排，含原话、修订和存证信息 | 手工修改调用 `client.save({id,title,body,state,owner,due})`。手工内容不伪装成会议原话 |
| 刷新或网络中断 | 保留 `jobId` | `client.resume(jobId)`，失败才用 `client.retry(jobId)`。复核失败会复用首稿 |
| 已完成或取消 | 移出提醒，历史仍能查 | 新建笔记首次撤销会归档。若返回 `NOTE_CHANGED`，先刷新，避免覆盖别人刚改的内容 |

提醒是打开工作台或整理会议时看到的未结事项。截止时间保留发言原文，当前没有系统推送或日历闹钟。`review.issues` 中的普通纠正可折叠查看，`question` 才需要突出。缺少建议时保留完整行动项，不能声称该任务已记住。

## 存证与对外发布

- `note.version === null` 显示「仅本机」。通过 `GET /note` 查看有版本的修订及对应根、交易记录。临时链与 ME 环境标识要分开。存证证明版本一致性，无法判断发言是否属实。
- 不逐条要求签名。用户主动点「批量存证」且 `book.localEdits > 0` 时，`await client.prepareAnchor()` 得到草稿，显示变更数量后走原有钱包发送和 `POST /confirm`。已有偏好签名可以在 `POST /versions` 同一次请求传 `includeNotes: true`。钱包打开期间的新改动留在本机。
- 分享前沿用已有的 [复核与发布流程](../apps/api/README.md#independent-meeting-review)。更换受众、改正文或签名产生新版本时，使用 `result.review.proposalId` 重新复核。仍需人决定的披露问题和最终外发签名保留，禁止自动批准。静默保存笔记不等于授权对外发送。
- 纪要原文会交给配置的两个模型，第一轮可见活跃笔记索引，第二轮另可见选中的笔记正文。只使用获准送入模型的内容。不要把 `result.review`、`notes`、整个任务对象或笔记索引放进外发文稿。
- 需要可读副本时运行 `npm run notes:export -- weekly-retail`。持久服务另设 `MEMO_OWNER`，必要时设 `MEMO_URL`。生成的 `MEMORY.md`、`ARCHIVE.md` 和 `notes/*.md` 在 `apps/api/.local` 新目录中。它们是明文副本，直接改文件不会写回。跨设备校验使用已签版本的加密备份，本机未签改动不在其中。

## 样本与验收

[离线数据](../fixtures/notes/meetings.json) 的 `sessions` 依次含五场的 `request` 和成功响应 `job`，可直接把 `sessions[i].job` 传给上面的渲染代码。示例中的账户和交易均来自已销毁的本地链，不能把这些 ID 发到新启动的服务上。在线回放时传 `sessions[i].request.meeting` 给 `client.meet`，使用本次会话的账户。

| 场次 | 预期结果 | 未结数 |
| --- | --- | --- |
| A 认领 | 林嘉周五 16:00 前交回执清单 | 1 |
| B 改期 | 同一条笔记变为下周一 10:00 前 | 1 |
| C 海报讨论 | 不新增待办，保留跨会提醒 | 1 |
| D 换人提议 | 原负责人和交期不变 | 1 |
| E 确认收件 | 任务完成，可查看三次修订的来源 | 0 |

后端原始接口和返回类型以 [共享类型](../packages/schema/index.ts) 为准。`POST /meetings/jobs` 一次提交，`GET /meetings/jobs?jobId=…` 读结果，成功响应已含 `result` 和 `notes`。无需手工串联两次模型请求。
