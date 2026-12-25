# ADR-0024：一句话记账的英文输入与多语言 prompt

- 日期：2026-12-25
- 状态：已接受
- 关联：补充 ADR-0004（LLM 契约）、ADR-0011（金额脱敏）、ADR-0016（提示词缓存）、
  ADR-0021（界面多语言）第 6 条、ADR-0022（新数据语言）、ADR-0023（结构化错误）

## 背景

ADR-0021 已让界面、Material 组件与结构化错误支持中英文，ADR-0022 让新写入账本
的默认别名/摘要按创建时界面语言生成。但一句话记账的 core system prompt 仍固定
要求中文输入、中文摘要与中文别名，金额脱敏规则也以中国货币单位、中文数字和
中文日期/数量写法为主。英文界面下示例 chip 虽已翻译为英文，完整英文自然语言
记账（如 `lunch 35`、`taxi yesterday 12.5`、`salary 2000 USD`）仍无法可靠脱敏
并生成英文摘要/别名。

## 决策

1. **语言来源与 API 兼容**：
   - core 的 `LlmClient.parseEntry`、`parseEntryDraft`、`suggestAccountName`
     新增可选 `languageCode` 参数，默认 `'zh'`，内部用 `DataLanguage.fromCode`
     解析（`en*` 使用英文，其余回退中文），保持直接调用方、既有测试与 CLI
     默认中文行为不变。
   - GUI 通过 `context.dataLanguageCode` 显式传入当前有效界面语言
     （`lib/ui/llm_entry_dialog.dart`、`lib/ui/widgets/account_name_editor.dart`
     中的默认 LLM 调用）；
     确认脱敏/错误提示继续经 `context.localizeError` / `localizeMaskIssue` 按
     错误码生成对应语言文案。
   - CLI `quick` 在未做完整 CLI 多语言（issue #23）前，将 `errorLanguage`
     映射为 LLM 的 `languageCode`，默认仍为中文，不改变现有中文输出。

2. **独立的中英文 prompt 模板**：
   - 交易解析英文 prompt 要求理解英文/中文自然语言输入（含
     `lunch 35`、`taxi yesterday 12.5`、`salary 2000 USD` 等写法），未指明日期
     时使用当前日期，相对日期（today/yesterday/tomorrow/weekday）按当前日期
     计算，未指明币种使用默认货币，narration 与 newAccount.name 输出英文摘要/
     别名；JSON schema 与复式记账规则保持不变。
   - 账户命名英文 prompt 保持相同 JSON 契约与路径规则，`name` 要求简洁英文
     别名；中文 prompt 原文与行为保持不变。
   - **缓存友好顺序（延续 ADR-0016）**：每种语言的模板均按固定角色与规则 →
     账户列表 → 动态上下文（当前日期、默认货币、默认扣款账户、脱敏占位符规则）
     排列；日期变化只影响末尾上下文，同一语言下跨日固定前缀不变。账户列表
     别名标签在英文 prompt 中本地化为 `(alias: ...)`，位置不变。

3. **金额脱敏扩展英文写法并保持安全策略**：
   - 扩展货币识别：`$`、`€`、`£`、`¥`、`₩` 等符号与
     `USD/EUR/GBP/JPY/HKD/CAD/AUD/SGD/KRW/CNY/RMB` 代码，以及
     `dollars/dollar/euros/euro/pounds/pound/yen/yuan` 单词，均支持前置/后缀
     货币语境；金额数字仍替换为 `__MB_AMOUNT_N__`，返回后在本地还原原始数字。
   - 英文日期与时间表达式不作为金额，也不触发错误：ISO/斜杠/短横线日期
     （`2026-12-25`、`12/25/2026`、`25-12-2026`）、月份名日期
     （`Dec 25`、`25 Dec`、`December 25, 2026`、`May 2026`）、序数
     （`25th`、`1st`、`2nd`、`3rd`）、时间（`12:30 pm`、`5pm`、`5 pm`）以及
     `today/yesterday/tomorrow/next Monday` 等无数字相对日期词。
   - 英文数量词与度量单位（`2 cups`、`3 items`、`5 people`、`2 hours`、
     `30 minutes`、`3 days`、`2 weeks`、`3 months`、`2 years`、`kg/km/ml/cm/m`
     等）不脱敏、不报错。
   - **安全优先不变**：无法安全识别的写法（`2k`、科学计数法 `1e3`、不规范
     千分位 `1,00,000`、中文数字金额等）仍生成结构化 `LlmMaskIssue`，默认
     暂停发送、不部分脱敏；只有用户明确同意本次才发送原文。中文既有脱敏规则与
     测试行为保持不变。

4. **错误文案**：
   - 复用 ADR-0023 的结构化错误模型，不引入正则文案翻译；补充
     `CoreErrorCode.llmNotConfigured` 中英文模板，替代 GUI 中未配置 LLM 的
     原始中文 `StateError`。
   - 脱敏提示、LLM 请求失败/解析失败/超时/未配置等均通过 `CoreError.messageIn`
     与 `formatCoreError` 输出英文；`LlmAmountMaskingException.messageIn` 按
     语言组合 issues 文案与分隔符（中文 `；`，英文 `; `）。

## 理由

- core 显式接收语言参数、默认中文，与 ADR-0022 的 `languageCode` 约定一致，
  既打通英文界面又不破坏 CLI/直接调用方。
- 语言作为独立 prompt 模板可保持各自固定前缀稳定；把日期等易变上下文留在
  末尾，避免语言扩展破坏 ADR-0016 的缓存复用。
- 脱敏规则宁可暂停不静默猜错：英文扩展只增加可确定的货币/日期/数量识别，
  不改变无法处理时的阻断策略与本地还原流程。

## 后果

- 英文界面下可直接输入英文一句话（如 `lunch 35`、`taxi yesterday 12.5`、
  `salary 2000 USD`），生成英文摘要草稿或给出可理解的英文提示；中文界面
  与既有中文输入行为不变。
- 新增英文 prompt、脱敏、GUI 语言传递及 CLI `quick` 语言映射的单元/组件测试；
  继续禁止 LLM 直接生成文本落盘，所有草稿仍经核心校验与用户确认。
- 后续 CLI 全面多语言（issue #23）可直接复用 `languageCode` 与结构化错误入口；
  新增金额/日期写法时先补充安全识别与中英文测试，避免误报或漏脱敏。
