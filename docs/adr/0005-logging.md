# ADR-0005: 可开关的本地日志

- 日期：2026-12-06
- 状态：已接受

## 背景

一句话记账依赖外部 LLM 服务，出问题时仅靠界面错误提示难以定位：需要看到实际发送的提示词、用户输入、模型原始响应与解析结果。同时，账本打开/保存、交易增删改等关键操作也需要可追溯记录。

日志涉及用户隐私（账本内容、自然语言输入），因此必须默认关闭、由用户显式开启，并且不能影响主流程。

## 决策

1. **日志模块放在 core**：新增 `packages/core/lib/src/logging.dart`，纯 Dart，GUI 与 CLI 共用；UI 只负责开关与展示路径。
2. **独立配置文件，默认关闭**：
   - 路径：`$HOME/.master_bean/logging.json`（Windows `%USERPROFILE%\.master_bean\logging.json`；移动端为应用文档目录）
   - 字段：`enabled`（默认 `false`）、`directory`（可选，默认 `$HOME/.master_bean/logs`）
   - 环境变量覆盖：`MBEAN_LOG=1|true|yes` 开启、`MBEAN_LOG=0|false|no` 关闭；`MBEAN_LOG_DIR` 指定目录
   - 日志配置与 LLM 配置分离，避免保存 LLM 设置时意外重置日志开关
3. **按天 JSON Lines**：启用后写入 `mbean-YYYY-MM-DD.log`，每行一个 JSON 对象，字段含 `time`、`level`、`category`、`data`、`error`、`stackTrace`。便于人工查看与脚本分析。
4. **记录范围**：
   - LLM：请求参数（baseUrl/model/货币/日期/用户输入/system prompt）、HTTP 状态与原始响应、解析后的交易草稿、异常
   - 账本：新建/打开/保存/外部保存同步、打开或保存失败
   - 交易：新增/修改/删除
   - 账户：新增/编辑/关闭/改名
   - CLI：启动参数
5. **安全与降级**：
   - **绝不记录 apiKey**；日志中只出现 baseUrl、model 与请求/响应正文
   - 未启用时所有写入为空操作，不创建目录或文件
   - 日志写入异常被静默忽略，绝不影响记账主流程
6. **运行时开关**：`AppLogger.instance.configure(...)` / `configureFromConfig()` 可在不重启的情况下切换；GUI 设置页“诊断日志”开关保存后立即调用 `configure` 生效。

## 理由

- 默认关闭 + 本地文件，隐私风险可控；用户主动开启即表示知情
- JSONL 无需引入第三方依赖，跨平台、易解析
- 日志与 LLM 配置解耦，避免现有设置页保存逻辑覆盖日志开关
- 失败静默保证日志永远不会成为新的故障源

## 后果

- 日志文件会随使用增长；当前按天分文件，暂不做自动清理，后续可在 UI 中提供“打开日志目录/清理”入口
- 移动端需在启动时设置 `LogConfig.configPathOverride` / `directoryOverride`（已在 `main.dart` 处理）
- 原 UI 重构计划中的 ADR-0005 顺延为 ADR-0006
