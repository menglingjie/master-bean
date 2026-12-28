# ADR-0016: OpenCode Go 会话头与 LLM 提示词前缀缓存

- 日期：2026-12-22
- 状态：已接受
- 关联：补充 ADR-0004（自然语言记账 LLM 契约）

## 背景

使用 OpenCode Go 订阅（`https://opencode.ai/zen/go/v1`）调用 OpenAI 兼容接口时，
不带 `x-opencode-session` 请求头会返回 HTTP 400 `MissingSessionID`。OpenCode Go
要求客户端为每个会话发送稳定会话 ID，用于固定路由和复用 prompt cache，并建议
客户端使用自己的 User-Agent 标识身份。

同时，原 system prompt 把当前日期等每次都变化的上下文放在最前面。即使模型或网关
支持自动前缀缓存，日期变化也会让整段前缀失效；同一进程内每次请求新建随机会话也
不利于网关把请求固定到同一路由。

## 决策

1. `LlmClient` 在请求 `opencode.ai`（含子域名）时发送 `x-opencode-session` 与
   `x-opencode-client: master-bean`；所有 LLM 请求发送 `User-Agent: MasterBean/1.0`。
   其他 OpenAI 兼容服务不发送 OpenCode 专属头；如 OpenCode 经由自定义反代地址访问，
   当前不会自动附加，需使用 `opencode.ai` 域名。
2. 默认会话 ID 为按功能持久化的 UUID v4：首次使用时生成并保存到统一配置
   `llmSession.features.<feature>`（当前为 `entry` 与 `account_name`），各功能
   跨重启保持不变且互不共用（2026-12-23 修订，见文末），便于网关固定路由与复用
   缓存。`LlmClient` 构造函数保留可选 `sessionId` 参数，显式传入时覆盖持久值；
   未来多轮对话可按对话传入不同 ID。
3. `parseEntry` 的 system prompt 调整为缓存友好顺序：固定角色与规则在前，账户列表
   居中，当前日期、默认货币、默认扣款账户和脱敏规则等易变上下文放在最后。
4. 不向 OpenAI 兼容请求体添加 `cache_control` 等 Anthropic 风格显式缓存字段：当前
   走 `/chat/completions`，多数 Go 模型使用隐式前缀缓存，部分模型（如 Kimi/GLM）
   会拒绝不兼容的缓存字段。缓存收益由稳定会话 + 稳定前缀获得，具体命中情况可从
   响应 `usage`（如 `cached_tokens`）观察。
5. `suggestAccountName` 同样采用固定说明与输出格式在前、动态账户列表在末尾的
   结构，账户列表变化时仍可复用前面的固定提示词前缀。

## 理由

- 只添加 OpenCode Go 明确要求且通用的会话头，可同时兼容 OpenAI、DeepSeek、Ollama
  等现有 OpenAI 兼容服务。
- 不引入模型特判或非标准请求字段，避免跨服务兼容风险。
- 稳定前缀几乎零成本，且对支持自动前缀缓存的所有服务都有效。

## 后果

- 设置页 API 地址可填写 `https://opencode.ai/zen/go/v1` 直接使用 OpenCode Go 订阅。
- 跨日、跨不同输入（只要账户列表不变）可复用固定规则与账户列表前缀缓存；账户列表
  变更后前缀缓存自然失效并重新建立。
- 非 OpenCode 地址不再收到 `x-opencode-*` 专属头，避免向无关服务暴露会话标识。

## 修订

### 2026-12-23：会话 ID 跨重启持久化并按功能区分

原实现只在进程内静态生成 UUID，关闭重开应用后 `x-opencode-session` 会变化，
导致网关路由亲和与缓存复用更容易失效。会话 ID 现持久化在统一配置
`llmSession.features.<feature>`，一句话记账使用 `entry`，账户命名建议使用
`account_name`，各功能独立生成且跨重启稳定；配置目录不可写时退回进程内稳定
临时 ID，不影响请求主流程。

两个功能逻辑上是不同的单轮任务，分离会话可避免共用路由/会话状态；它们的
system prompt 完全不同，本就不共享可用前缀，共用会话也不会带来额外缓存收益。

同时明确：稳定会话 ID 只解决路由亲和，不能保证每次请求都命中缓存。以
DeepSeek V4.1 Flash 为例，前缀缓存按「完整缓存前缀单元」命中：连续两次请求
共享同一 system prompt、但 user 内容不同时，第二次不会立即命中共享前缀；
系统识别到公共前缀后（通常需多次不同输入请求）才会持久化该公共前缀，后续
请求才可复用。此外共享前缀很短时收益也有限，OpenCode Go 路由到不同上游
节点时仍可能未命中，属于网关/上游行为。

### 2026-12-25：多语言 prompt 变体保持缓存结构

一句话记账与账户命名新增英文 prompt 变体（ADR-0024），按 `languageCode`
在独立的中/英文固定模板间选择。两种模板均保持「固定角色与规则 → 账户列表 →
动态上下文（日期、默认货币/扣款账户、脱敏占位符规则）」的顺序：日期变化只
影响末尾上下文，同一语言下跨日固定前缀不变；账户列表别名标签在英文模板中
本地化为 `(alias: ...)`，不改变其在固定规则之后、动态上下文之前的位置。
