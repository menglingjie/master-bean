# ADR-0014: 统一软件配置文件

- 日期：2026-12-16
- 状态：已接受
- 关联：修订 ADR-0005（日志配置路径）、ADR-0008（自动保存配置路径）、ADR-0013（行情网关配置路径）

## 背景

随着功能增加，本机设置被拆分到多个文件：`config.json`（LLM）、`logging.json`、
`save.json`（自动保存）、`investment.json`（估值口径）、`quotes.json`（行情网关）。
用户需要在多个文件中查找和修改设置，自动保存开关单独占一个配置文件也不符合
“软件配置应集中管理”的预期。

## 决策

1. **单一配置文件**：所有设置统一保存在 `$HOME/.master_bean/config.json`
   （Windows `%USERPROFILE%\.master_bean\config.json`；移动端为应用文档目录下的
   `config.json`），按顶层分区存放：
   - `llm`：`baseUrl`、`apiKey`、`model`、`defaultPaymentAccount`、`maskAmounts`
   - `autoSave`：`enabled`
   - `logging`：`enabled`、`directory`
   - `investment`：`basis`
   - `quoteGateway`：`enabled`、`endpoint`、`apiKey`、`timeoutMs`
2. **读改写保留其他分区**：各配置类保留原有 `load()`/`save()` 接口，但在 core 新增
   `AppConfig` 统一读写工具（`packages/core/lib/src/app_config.dart`），每次保存只更新
   自己的分区，保留其他分区与未知字段，避免保存一项设置覆盖另一项。统一路径可通过
   `AppConfig.configPathOverride` 覆盖；原各配置类的 `configPathOverride`
   转发到同一路径，保持测试与既有调用兼容。
3. **向后兼容读取 + 启动迁移**：读取时若统一文件缺少分区，回退读取同目录旧版
   独立文件（`save.json`/`logging.json`/`investment.json`/`quotes.json`）或旧版
   `config.json` 顶层 LLM 字段。GUI 启动时调用 `AppConfig.migrateLegacy()`，把旧文件
   合并进 `config.json`，写入成功后删除已合并的旧文件；失败时只记日志，不阻塞启动。
4. **环境变量覆盖不变**：`MBEAN_LLM_*`、`MBEAN_LOG`、`MBEAN_LOG_DIR` 仍优先于文件。

## 理由

- 用户只需维护一个配置文件，设置页展示的配置路径也只有一个。
- 保留各配置类接口与旧文件回退，升级不丢已有设置，CLI/GUI 共用实现不变。
- 分区读改写避免统一后重新引入“保存 LLM 设置冲掉日志开关”的问题。

## 后果

- 设置页保存会依次更新统一文件的对应分区；所有分区都在 `config.json` 中。
- 旧版独立配置文件在首次启动迁移后不再使用，后续版本只需维护统一文件结构。
- 新增配置项时需在 `AppConfig` 文档与迁移键集合中登记对应分区。
