# ADR-0004: 一句话记账——纯 LLM 填表单管线

- 日期：2026-12-04
- 状态：已接受（v2，取代同日"规则优先"版本）

## 背景

M3 目标：自然语言一句话记账。初版方案为"本地规则解析优先、LLM 兜底"。用户讨论后明确决策：**不做规则解析，直接使用 LLM**，且 LLM 结果不做独立草稿页，而是填入现有记账编辑器。

## 决策

### 管线（唯一路径）

```
用户输入 + 当前账户列表（open 账户及别名）+ 当前日期
  → OpenAI 兼容 API（core LlmClient）
  → JSON 草稿（日期/摘要/payee/postings）
  → core 校验（账户必须已 open、金额可解析、构造 Transaction）
  → 打开 TransactionEditor 预填（新增或编辑模式）
  → 用户修改或保存 → 既有 core 校验 + 自动平衡 → 入账
```

- **无规则解析、无独立草稿预览页**：LLM 只是"表单填充器"，最终确认永远在编辑器
- **禁止 LLM 直接落盘**；账户合法性、金额、平衡全部由 core 确定性校验

### 入口

1. GUI 主页"一句话"按钮：LLM 输入框 → 生成 → 自动打开编辑器预填
2. 新增/编辑记账页内"AI 填充"按钮：唤出同一 LLM 输入框 → 用结果替换当前表单内容（用户可继续修改）
3. CLI：`mbean quick <file> <文本>` → 打印草稿 → 确认入账（`--yes` 跳过）

### LLM 契约（core `llm.dart`）

- `POST {baseUrl}/chat/completions`，OpenAI 兼容（DeepSeek/通义/Ollama 等均可）
- system prompt：给出当前日期、货币（默认 CNY）、账户列表（账户名+别名），要求只输出 JSON：
  `{"date":"YYYY-MM-DD","narration":"...","payee":null,"postings":[{"account":"...","amount":"35"|null,"currency":"CNY"}],"newAccount":null}`
  账户优先来自列表；支出/收入按复式惯例（支出：费用正、资产/负债负；收入：资产正、收入负）；未指明付款账户时用默认资产账户；无法确定时给最合理选择
- core 解析与校验：JSON 提取（容忍 ```json 包裹）、账户存在性、金额格式、日期格式
- 2026-12-23 扩展（ADR-0018）：已有账户都不适合时，模型可返回一个
  `newAccount:{"account":"...","name":"..."|null,"currency":"CNY"}` 建议并在
  postings 中引用；core 校验路径合法且未重复，GUI 预填新增账户界面，用户确认后
  再进入编辑器。

### 配置

- 字段：`baseUrl`、`apiKey`、`model`
- GUI 设置页（主页齿轮入口），保存到本地 JSON 配置文件：
  `$HOME/.master_bean/config.json`（Windows 为 `%USERPROFILE%\.master_bean\config.json`）
- CLI 读取同一配置文件，环境变量 `MBEAN_LLM_BASE_URL` / `MBEAN_LLM_API_KEY` / `MBEAN_LLM_MODEL` 可覆盖
- 未配置：GUI 入口提示先去设置；CLI 报错并提示配置方法
- 注意：apiKey 本地明文存储，文档中提示风险；配置文件在仓库外，不入库

## 理由

- 用户决策：规则解析覆盖率有限且维护关键词表成本高，LLM 直接理解中文表达更通用
- 复用编辑器作为唯一确认入口，交互一致、实现最简、无重复校验逻辑

## 后果

- 一句话记账依赖网络与 LLM 服务可用性；无配置/离线时只能手工记账
- 本地小模型（Ollama 等）只要兼容 OpenAI API 即可使用，无需特殊适配
