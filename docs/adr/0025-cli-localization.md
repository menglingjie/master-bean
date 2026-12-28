# ADR-0025：CLI（mbean）输出国际化

- 日期：2026-12-25
- 状态：已接受
- 关联：补充 ADR-0021（界面多语言支持）第 6 条；结合 ADR-0014（统一配置）、
  ADR-0023（结构化错误）、ADR-0024（多语言 LLM 输入）

## 背景

GUI 已按 ADR-0021 支持中英文切换，语言偏好保存在统一配置 `locale.language`，
core 错误也已结构化（ADR-0023）并支持中英文 LLM prompt 与脱敏提示（ADR-0024）。
但 `packages/cli` 的 `mbean` 命令说明、列表输出、入账反馈、脱敏确认与错误提示仍
全部硬编码中文，英文界面用户或脚本无法获得英文 CLI 输出。同时 CLI 既有中文输出、
交互语义与退出码（0/1/64/66）已被脚本与测试依赖，不能在改造中改变。

## 决策

1. **支持中文（zh）与英文（en），CLI 默认保持中文**：
   - 未配置 `locale`、没有语言覆盖时，CLI 输出与之前完全一致（中文），不因宿主
     locale 变化改变默认行为，保护既有脚本与测试。
   - 支持通过 `--lang`、`MBEAN_LANG` 或配置使用 `system`：按
     `Platform.localeName` 解析，英文系统（`en*`）使用英文，其余及不支持的语言
     回退中文，与 ADR-0021 一致。显式 `--lang`/`MBEAN_LANG` 也接受带地区后缀的
     `zh-*`/`en-*`。

2. **语言解析优先级**（`resolveCliLanguage`，每次调用独立解析）：
   1. 命令行全局选项 `--lang <zh|en|system>`（支持 `--lang zh` 与 `--lang=zh`）；
   2. `runMbean` 的显式 `errorLanguage` 参数（兼容既有调用方与测试的编程式覆盖）；
   3. 环境变量 `MBEAN_LANG`；
   4. 统一配置 `~/.master_bean/config.json` 的 `locale.language`（经 core
      `LocaleConfig.load()` 读取，支持 `AppConfig.configPathOverride`）：
      `zh`/`en` 直接生效，`system` 按系统语言解析；配置文件缺失、没有 `locale`
      分区或值为空时保持中文默认；
   5. 默认中文。
   - 无效的 `--lang` 或 `MBEAN_LANG` 不静默回退：按更低优先级解析出的回退语言
     输出明确的本地化错误（含非法值）并打印用法，退出码 64，且不读写账本文件。
   - `--lang` 注册为全局选项，可放在命令前、命令后或与 `help` 搭配
     （如 `mbean --lang en help`、`mbean --lang en accounts main.bean`、
     `mbean accounts main.bean --lang en`）。

3. **CLI 文案目录与核心错误复用**：
   - 新增 `packages/cli/lib/src/cli_l10n.dart` 的 `CliL10n`（纯 Dart，不依赖
     Flutter），以 `DataLanguage` 在中文原文与英文译文间选择；覆盖入口说明、
     命令说明、选项帮助、用法错误、accounts/txns 输出、add 反馈、check 汇总与
     失败明细、quick 的草稿/脱敏/确认/取消/入账反馈以及 CLI 自有错误。
   - 中文文案保持逐字不变；英文提供完整译文，缺失新文案时须同时补齐中英文。
   - core 结构化错误继续统一经 `formatCoreError(..., language:)` 输出；脱敏问题
     通过 `LlmMaskIssue.localizedMessage(language)` 输出；`parsePostingArg` 增加
     可选 `language` 参数（默认中文，兼容旧调用）。
   - args 包自带的 `Usage:`/`Available commands:` 等框架标题保持包默认输出
     （既有中文模式即如此）；所有项目自有文本在英文模式下均为英文。

4. **`quick` 行为与语言一致**：
   - 有效 CLI 语言决定 LLM `languageCode`（`en`/`zh`）、脱敏提示语言及全部交互
     输出；英文模式下 prompt、草稿、账户建议、确认与入账反馈均为英文。
   - 金额脱敏安全策略、`--allow-unmasked` 授权方式与确认语义保持不变；`--yes`
     仍不绕过脱敏失败后的隐私确认，未发送/取消仍返回 1。

5. **退出码保持不变**：
   - `0`：成功（包括 `help` 与无交易/无账户等正常空结果）；
   - `1`：`StateError`（如无 open 账户、LLM 未配置）、脱敏/入账取消、check 存在
     不平衡交易；
   - `64`：`UsageException`、`ArgumentError`、`FormatException`、非法语言覆盖值；
   - `66`：账本文件不存在（`PathNotFoundException`）。

6. **可测试性与确定性**：
   - `runMbean` 增加可选注入参数 `environment`、`configPath`、`platformLocale`、
     `errorOutput`，默认分别使用进程环境、统一配置默认路径、系统 locale 与
     `stderr`；既有调用方式保持兼容。
   - CLI 测试隔离并恢复 `LocaleConfig`/`LlmConfig` 的 `configPathOverride`，
     注入空环境与固定平台 locale，避免依赖宿主配置或系统语言。

## 理由

- 默认中文且退出码不变，保证既有脚本、CI 与中文用户行为完全兼容；
- 复用统一配置 `locale.language` 与 core 的错误/LLM 语言能力，避免 CLI 另建配置
  或重复维护错误翻译；
- 先解析语言再构建命令解析器，使命令说明、选项帮助与用法错误都能一次性按目标
  语言生成，无需在运行时拼接或正则翻译；
- 无效覆盖值显式报错而非猜测，避免脚本误用语言值却静默得到错误语言输出。

## 后果

- CLI 新增用户可见文本时，必须在 `CliL10n` 同时提供中英文，并补充中英文输出测试。
- 修改语言解析优先级、默认语言或退出码约定需同步更新本 ADR、ADR-0021 与 README；
  新增语言需扩展 `parseCliLanguageValue`、`CliL10n` 与测试。
- `system` 在 GUI 与 CLI 的解析规则一致（英文用英文、其余回退中文），但 CLI
  未配置 `locale` 时默认中文，不跟随宿主语言。
