# MemoAnchor · ME Pass 授权联调

[接口总览](API.zh-CN.md) · [OpenAPI](openapi.json) · [开放平台操作指南](https://mepassportal-open.mec.me/zh-TW/docs/article_1) · [授权 API](https://mepassportal-open.mec.me/en-US/docs/article_5)

## 先跑本地版

从 `main` 拉取，要求 Node.js 24.12+。首次安装后只需运行最后一行。

```bash
cd apps/api
npm ci
npm run dev:pass
```

后端默认监听 `http://127.0.0.1:8787`。Android 官方模拟器使用 `http://10.0.2.2:8787`，USB 真机可执行 `adb reverse tcp:8787 tcp:8787` 后使用回环地址。模拟平台、身份、测试钱包和本地 EVM 都在本机启动，关闭服务后清空。无需申请开发者账号、提供真实个人资料或领取测试币。

| 需要验证 | 在 `apps/api` 运行 |
| --- | --- |
| 手机手动联调，文本检索 | `npm run dev:pass` |
| 手机手动联调，真实 GLM 写入及检索 | `npm run dev:pass -- --magpie` |
| 全自动演示授权、写入、更正、签名、篡改告警和回滚 | `npm run demo:remember -- --pass` |

后两项需要本机 Magpie 网关和 `zhipu/glm-5.3-flash`。真实模型会收到输入和笔记索引，请用虚构内容演示。

## Flutter 调用顺序

先请求 `GET /health`。`mePass=sandbox` 时使用本节的模拟授权入口，`configured` 时走真实平台，`off` 或缺省时隐藏该入口。`readOnly=true` 是公开链上样例，直接进入只读浏览。

```mermaid
sequenceDiagram
    participant C as Flutter
    participant B as MemoAnchor 后端
    participant P as ME Pass 或本地模拟平台
    C->>B: POST /auth/me-pass/start
    B->>P: HMAC 签名申请一次性授权码
    P-->>B: authCode、过期时间
    B-->>C: authCode、pollToken、规范化地址
    C->>P: 使用 authCode 请求授权
    P->>B: GET /auth/me-pass/callback
    B->>P: 用回调令牌请求加密授权信息
    B->>B: 解密并比对应用及钱包
    C->>B: POST /auth/me-pass/poll
    B->>B: 核对工作区和 ME ID 绑定
    B-->>C: approved 和一次性领取的本地会话
    C->>B: GET /memory 带 Bearer 令牌
```

| 步骤 | 请求 | 参数和处理 |
| --- | --- | --- |
| 1 | `GET /health` | 沙盒使用每次启动时返回的 `demoOwner` 和 `agentId`。正式环境使用用户选择的账户 |
| 2 | `POST /auth/me-pass/start` | JSON 传 `owner,agentId`。接受 `me1…` 或 `0x…`。保存响应的 `appCode,authCode,pollToken,expiresAt,owner,agentId` |
| 3 | 交给授权方 | 沙盒调用 `POST /dev/me-pass`，传 `authCode,decision`。真实应用只把平台所需的授权信息交给 ME Pass，按获批的实际授权入口操作 |
| 4 | `POST /auth/me-pass/poll` | JSON 传 `authCode,pollToken`。`pending` 时可每两秒重试，达到 `expiresAt` 即停止 |
| 5 | `GET /memory` | `status=approved` 时取 `login.owner` 和 `login.agentId` 为查询参数，请求头带 `Authorization: Bearer <login.token>`。后续同一工作区沿用此令牌 |

第 3 步的 `pollToken` 只留在发起登录的设备中，不能放进二维码、授权链接或日志。第 4 步成功后只能领取一次会话，重复领取返回 `401 AUTH_REQUIRED`。平台回调不会向浏览器返回会话。服务重启或八小时到期后重新登录。

| 沙盒 decision | 轮询状态 | 处理 |
| --- | --- | --- |
| 尚未决定 | `pending` | 保留等待状态，不能读私人笔记 |
| `approve` | `approved` | 返回 `login`，`authMethod=me_pass`。使用 `demoOwner` 才会成功 |
| `cancel` | `cancelled` | 终止等待，不建立会话 |
| `mismatch` | `denied` | 模拟授权地址与原地址不同，提示核对钱包 |
| 已过期 | `expired` | 重新申请授权码 |

每次测试用新的 `start`。沙盒下登录后可沿用 [快照、签名与确认流程](API.zh-CN.md#第一轮本地联调)，`/dev/send` 同样要求会话。`npm start` 不注册任何 `/dev/*` 路由。

## 真实应用申请与后端配置

1. 在 [ME Pass 开放平台](https://mepassportal-open.mec.me/zh-TW/login) 扫码，首次登录后申请开发者认证。提交后可到控制台查看审核状态。获得开发者资格后再进入应用管理创建应用。
2. 可填写 `MemoAnchor`、开发版、工具类、有团队开发能力。应用如区分授权应用与小程序，独立 Flutter 应先确认授权应用支持的拉起方式。主体、联系方式、体验成员按实际资料填。Logo 建议 512×512 的 PNG，按平台要求控制在 2 MB 以内。
3. 简介可填「个人 AI Agent 记忆管理工具，支持记忆追溯、完整性核验和版本恢复。」申请理由可填「团队正在参加 HARBOR 黑客松，希望使用 ME Pass 授权登录，并结合 ME Network 验证个人智能体的记忆快照与工具操作。」
4. 准备真实公网 HTTPS 回调，长度不超过 100 字符。固定路径为 `/auth/me-pass/callback`。只让此路径转发到运行同一实例的后端，保留查询参数，关闭反向代理对该路径的完整 URL 日志。不要把本地私有 API、开发服务或 Magpie 整体公开。
5. 获取可授权应用的 `appCode`、`secretKey` 以及 ME 提供的授权服务器地址。把以下配置写入后端本机 `apps/api/.env`，沿用 [ME 测试网变量](../apps/api/.env.example)。禁止把密钥发给客户端或提交到仓库。

```dotenv
ME_PASS_AUTH_BASE_URL=https://<平台提供的接口域名>/customer/openWeb/app/auth
ME_PASS_APP_CODE=<应用编号>
ME_PASS_SECRET_KEY=<仅保存在后端的密钥>
```

上面是格式示意，API 域名以获批应用的环境配置为准。它与应用自己的回调域名不同。重启 `npm start`，确认 `/health.mePass=configured`。此状态只表示后端已配置。未配置时原有钱包签名登录仍可用。

| 服务端步骤 | 行为 |
| --- | --- |
| 申请授权码 | `POST /createMiniappAuthCode`，范围 `user_info`，按官方字段顺序用 HMAC-SHA256 签名 |
| 回调 | `GET /auth/me-pass/callback`，由平台传 `code,accessToken,result,used,cancelResult`。仅扫描未授权时不发会话，兼容重复通知和 `&&code=` |
| 身份复核 | `GET /userAuthInfo?code=<accessToken>`，按平台格式解密，核对应用编号及钱包地址。授权资料和平台令牌不写入数据库 |
| 本地会话 | 轮询成功后按钱包和 Agent 限定会话。ME ID 关联单独查询 ME Hub，沿用已有绑定摘要，登录授权无法代替用户对链上交易的签名 |

后端保存短期授权状态于进程内。申请、回调、轮询须到同一实例。回调响应 `{ok:true}` 仅确认收件，客户端以 `poll` 为准。平台不可达或解密异常时返回 `503 ME_PASS_UNAVAILABLE`，未配置返回 `503 ME_PASS_UNCONFIGURED`。

## 单独核对 EVM 钱包签名

`npm run me:wallet -- <公开地址>` 会只读查询该地址在 ME 测试网的 ME ID 关联，另用临时 EVM 密钥检查真实登录处理器、会话读取和重放拦截。两项测试相互独立。

若钱包确实支持 EIP-191 消息签名，可用 `npm run me:wallet -- <公开地址> --interactive`。核对显示的挑战原文和地址，在自己的钱包内签名，把本次 65 字节 `0x` 签名粘贴到本机终端。只用于隔离验证，不持久化会话或发送交易。不要提交助记词、私钥或平台密钥。

[ME Pass JSBridge 文档第 5.14 节](https://mepassportal-open.mec.me/en-US/docs/article_2) 列出了 `sendAuthSign` 的若干交易类型。它没有明确给出通用 EIP-191 `personal_sign` 的手机调用格式。真机验收需分别记录平台授权、ME ID 查询和钱包对指定 EVM 调用的签名结果。
