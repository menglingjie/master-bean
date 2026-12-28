# MasterBean

跨平台复式记账软件，兼容 [Beancount](https://github.com/beancount/beancount) 纯文本账本格式，支持一句话记账（自然语言输入，可选接入大模型 API）。

## 特性（规划）

- **全平台**：Windows / Linux / macOS / Android / iOS，基于 Flutter 一套代码；界面 mobile-first 响应式（手机底部导航 + 全屏记账，桌面侧边导航 + 对话框），支持暗色模式
- **CLI 前端**：`mbean` 命令行工具，与 GUI 复用同一核心库，便于脚本化与服务器使用
- **复式记账**：遵循复式记账原理，借贷自动平衡校验
- **余额对账**：普通账户可直接录入期初金额，或随时用真实余额对账；投资平台现金与证券账户可在账户页设置期初持仓、管理子账户或对账调整，证券持仓也可在投资页持仓菜单或详情页调整份额与每份成本；差额均生成可审计的显式权益调整交易，不污染收支统计（ADR-0013、ADR-0017、ADR-0019）
- **投资记账**：股票/基金/ETF 买卖、记账前已有持仓的期初初始化与持仓份额/成本对账、现金分红与红利再投（按证券归属分红并计入累计收益）、FIFO 显式批次成本、手动更新价格/净值、按成本或市值统计，并按投资平台与证券汇总；基金可独立选择银行卡、余额宝等付款账户（ADR-0009、ADR-0020）
- **Beancount 兼容**：以 beancount 纯文本为账本事实来源，可版本管理、不被厂商锁定
- **一句话记账**：OpenAI 兼容大模型 API（可接本地 Ollama），按界面语言生成中文/英文 prompt，支持英文自然语言输入（如 `lunch 35`、`taxi yesterday 12.5`、`salary 2000 USD`）与英文摘要/别名；默认在发送前隐藏金额、由本机还原（中英文货币/日期/数量写法均识别），LLM 只负责填充记账表单；已有账户都不适合时可建议新增一个账户，经用户确认预填的新增账户界面并保存后，再进入记账页填入交易草稿；账户合法性、金额、借贷平衡均由核心库校验，用户确认后才入账（ADR-0004、ADR-0011、ADR-0018、ADR-0024）
- **记账内联新增账户**：记账页的账户选择器可直接「新增账户」，添加成功后返回记账页并自动选中新账户；账本没有账户时点击账户栏即可新建（ADR-0018）
- **多语言界面**：支持简体中文与英文，跟随系统或手动切换（设置页 → 语言），偏好保存在统一配置 `locale` 分区；已有账本中的别名/摘要等数据不翻译、不因切换语言改写，新账本与自动补建账户/投资交易的默认别名和摘要按创建时的界面语言生成，Material 内置组件同步本地化；core 与前端错误使用结构化错误码/参数按语言生成文案，一句话记账按界面语言生成中/英文 prompt 与英文脱敏提示；CLI `mbean` 同样支持中英文输出，默认中文，可由 `--lang` / `MBEAN_LANG` / 配置 `locale.language` 切换（ADR-0021、ADR-0022、ADR-0023、ADR-0024、ADR-0025）
- **数据自主**：账本即文件，同步交给 iCloud / WebDAV / Git 等用户自选方式
- **会话恢复**：自动记住上次打开/编辑的账本，再次启动直接恢复；Android 通过持久化的 SAF 授权恢复原文档

## 技术栈

| 层 | 选型 |
| --- | --- |
| UI | Flutter（五端） |
| 账本核心 | 纯 Dart package（`packages/core`），不依赖 UI |
| CLI | 纯 Dart（`packages/cli`，可执行名 `mbean`），复用核心库 |
| 存储 | beancount 文本为唯一事实来源；SQLite 仅作索引缓存（后期） |
| AI 输入 | 规则解析 + 可选 LLM（JSON 结构化输出） |

## 里程碑

| 阶段 | 内容 | 状态 |
| --- | --- | --- |
| M0 | 项目初始化：仓库、MIT、文档、留痕机制、Flutter 脚手架 | ✅ 完成 |
| M1 | 账本核心库：模型、复式校验、beancount 子集解析/序列化 | ✅ 完成 |
| M2 | 桌面最小可用：手工复式记账、账本浏览、文件读写；CLI 前端（ADR-0003） | ✅ 完成 |
| M3 | 一句话记账：纯 LLM 填表单（ADR-0004），GUI 设置页 + CLI `quick` | ✅ 完成 |
| M4 | 报表（资产负债/收支/试算平衡）+ Android | ✅ 完成 |
| UI | 界面重构：响应式布局（手机/平板/桌面）、设计系统、暗色模式（ADR-0005） | ✅ 完成 |
| M5 | 文件同步、导入导出、打磨；iOS 视条件排期 | 未开始 |
| M6 | 投资（股票/基金）：买卖、期初持仓初始化、现金分红、红利再投、FIFO 成本、净值更新、成本/市值统计（ADR-0009） | ✅ 完成 |

## 一句话记账（LLM）配置

GUI 右上角齿轮 → 填写 API 地址（OpenAI 兼容）、API Key、模型名，保存到统一配置文件 `~/.master_bean/config.json` 的 `llm` 分区（Windows 为 `%USERPROFILE%\.master_bean\config.json`）。CLI 读取同一配置，也可用环境变量 `MBEAN_LLM_BASE_URL` / `MBEAN_LLM_API_KEY` / `MBEAN_LLM_MODEL` 覆盖。

**OpenCode Go**：API 地址填写 `https://opencode.ai/zen/go/v1`（OpenAI 兼容 `/chat/completions`）。仅在请求 `opencode.ai` 域名时会自动携带跨重启持久化、按功能区分的稳定会话头 `x-opencode-session`（保存在统一配置 `llmSession.features.<feature>`，一句话记账与账户命名各自独立）和客户端标识，避免 `400 MissingSessionID`；system prompt 将固定规则与账户列表放在前部、日期等易变内容放在末尾，配合自动前缀缓存复用提示词（不发送部分模型会拒绝的 `cache_control` 字段）。注意前缀缓存需完整命中已持久化的公共前缀单元，连续不同输入请求不一定立即命中。

**默认扣款账户**：设置页可选。一句话未指明付款账户时（现金/信用卡/余额宝等多个来源难判断），LLM 一律使用默认扣款账户；文本明确提到（如"用现金"）优先；费用/收入账户由 LLM 按语义判断。生成后均可在记账页调整。

**发送前隐藏金额**：默认开启（`maskAmounts`，旧配置缺省时同样开启）。如“午饭 35 元”发送给 LLM 时变为“午饭 `__MB_AMOUNT_1__` 元”，模型返回占位符后由本机还原金额，再走原有校验。英文符号/货币代码/货币单词（如 `$35`、`2000 USD`、`500 dollars`）同样脱敏，英文日期（`Dec 25`、`12/25/2026`、`25th`）、时间（`12:30 pm`、`5pm`）与数量/度量单位（`2 cups`、`30 minutes`、`3 days`、`1.5kg`）会保留；日期、数量单位及紧贴英文单词的型号数字会尽量保留。遇到无法安全识别的金额写法（如“2万元”“1,00,000元”“5角”、没有阿拉伯数字的“三十五元”，或英文 `2k`、`1e3`）时，程序会**暂停发送并提示你修改描述**；也可在提示中明确选择**仅本次发送完整原文**，不会改变全局开关。CLI 使用同一配置，需在终端确认或显式传入 `--allow-unmasked`；`--yes` 不绕过隐私确认。设置页可关闭；中文大写金额、中文数字等非阿拉伯数字写法目前无法自动处理。

使用：GUI 右下角 ✨ 按钮，或记账/编辑页面内的 ✨（AI 填充）；CLI：`mbean quick main.bean "午饭 35 元"`，英文界面/英文 prompt 可输入 `lunch 35`、`taxi yesterday 12.5`、`salary 2000 USD`。若现有账户都不适合该笔交易，LLM 可返回一个新账户建议：GUI 会先弹出预填建议路径、别名、币种与日期的「添加账户」界面，确认添加后自动打开记账页并填入 LLM 的交易草稿；记账页内也可随时通过账户选择器新增账户并自动选中（ADR-0018）。

## 日志（可选，默认关闭）

日志用于排查 LLM 交互与账本操作问题。默认不写任何文件；在统一配置文件 `~/.master_bean/config.json` 的 `logging` 分区设置 `{"enabled": true}` 后，按天写入 `~/.master_bean/logs/mbean-YYYY-MM-DD.log`（JSON Lines）。也可用环境变量 `MBEAN_LOG=1` 开启、`MBEAN_LOG_DIR` 指定目录。

日志会记录 LLM 的提示词、脱敏后的用户输入、模型响应与解析结果，以及账本打开/保存、交易与账户增删改等关键操作；**不会记录 API Key**。正常脱敏成功时 `llm.request` 不会出现原始金额；用户明确选择仅本次发送原文或全局关闭脱敏时，请求会按原样记录并标记 `maskingBypassed`。脱敏检查暂停时只记录 `llm.mask_blocked`，不会产生请求日志。解析后的 `llm.draft` 是本地还原结果，仍可能含真实金额。日志目录可在配置中用 `directory` 字段覆盖。

GUI 设置页（右上角齿轮 → 诊断日志）可直接开关，保存后立即生效；页面同时显示当前日志目录。

## 自动保存（默认开启）

记账、增删账户等改动会自动写入当前账本文件，无需手动保存。开关保存在统一配置文件 `~/.master_bean/config.json` 的 `autoSave` 分区（Windows 为 `%USERPROFILE%\.master_bean\config.json`）：设置 `{"enabled": false}` 关闭，或在 GUI 设置页（右上角齿轮 → 自动保存）直接切换，保存后立即生效。

自动保存需要有已保存的账本文件：新建未命名账本，或移动端通过系统选择器打开、尚未保存过的账本，仍需手动保存一次；写盘失败（如权限不足）只记录日志，界面标题栏的 ● 圆点会继续提示未保存。

## 统一配置文件

软件设置统一保存在一个 JSON 文件 `~/.master_bean/config.json`（Windows 为 `%USERPROFILE%\.master_bean\config.json`；移动端为应用文档目录下的 `config.json`），包含 `llm`、`autoSave`、`logging`、`investment`、`quoteGateway`、`locale` 分区，互不覆盖。旧版本遗留的独立配置文件（`save.json`、`logging.json`、`investment.json`、`quotes.json`）会在启动时自动合并进 `config.json` 并清理。

## 上次账本自动恢复

应用会记录上次打开或编辑的账本，再次启动时自动恢复，无需重新选择文件。桌面端记录账本文件路径；Android 记录系统授予的 SAF 文档授权，并重新读取原账本；iOS 通过 security-scoped bookmark 恢复原地文档，可原地读写 Working Copy 等 Files 文件提供方中的账本并配合 Git 同步。若文件已被删除、移动或授权失效，应用仍会正常启动并显示错误提示。

## 新版本自动检测

GUI 每次启动后会异步检查 [GitHub Releases](https://github.com/menglingjie/master-bean/releases) 的最新正式版；发现更高版本时，弹窗展示当前/最新版本与发布说明，可选择打开对应下载页。应用不会自动下载或安装更新，也不会上传账本或配置。离线、请求超时或 API 限流时静默跳过，不影响启动和记账，下次启动会重试。

## 下载

从 [GitHub Releases](https://github.com/menglingjie/master-bean/releases) 下载各平台可执行程序（桌面 GUI、Android APK、iOS 未签名 IPA + `mbean` CLI，附 SHA256 校验和）。当前版本 **v0.12.0**：Linux x86_64 / Windows x86_64 / macOS / Android arm64 / iOS（未签名 IPA）。

**iOS 安装说明**：CI 会随 Release 提供 `master_bean-ios-arm64-unsigned.ipa`，该包未签名，无法直接安装到 iPhone；需使用 Sideloadly / AltStore 等工具以你的 Apple ID 签名后侧载，或在 Mac 上用 Xcode 打开 `ios/Runner.xcworkspace` 编译安装。免费 Apple ID 签名的应用 7 天后需重新签名；安装后可通过 Working Copy 打开仓库中的账本原地编辑并 Git 同步。

**Android 升级说明**：v0.3.0–v0.3.2 使用了各次 CI 构建的临时签名，升级到 v0.3.3 及之后版本需先备份账本并记录应用配置、卸载旧版再安装；从 v0.3.3 起各版本可正常覆盖升级。

## 发布流程（维护者）

推送版本 tag 即可，GitHub Actions 自动完成测试、桌面端、Android 与 iOS（未签名 IPA）构建及 Release 上传：

```bash
git tag -a v0.2.0 -m "..."
git push origin v0.2.0
```

发布说明（可选）：提交 `docs/release/<tag>.md`，CI 会作为 Release notes；缺省自动生成。macOS 包未签名；Android 当前提供 arm64 APK；iOS 提供未签名 arm64 IPA（需自行签名安装）。

Android release 签名私钥与口令通过仓库 Secrets `ANDROID_KEYSTORE_BASE64`、`ANDROID_KEYSTORE_PASSWORD`、`ANDROID_KEY_ALIAS`、`ANDROID_KEY_PASSWORD` 提供。私钥及口令须另有安全备份，不得提交到仓库；CI 会按 `android/release-cert.sha256` 校验最终 APK，证书不一致时拒绝发布。

## 文档与留痕

- `docs/adr/`：架构决策记录（ADR），重要技术决策均在此留痕
- `docs/progress/`：进度日志（`2026-12-06` 起转为本地留存，已加入 `.gitignore`、不再入库），每次工作记录完成内容、下一步与遗留问题，便于随时中断续做

## 开发

Flutter SDK 要求：stable（当前使用 3.50.1）。

```bash
flutter pub get
flutter run -d linux   # 桌面运行
flutter test           # UI 测试

# 核心库
cd packages/core && dart test

# CLI
cd packages/cli && dart test
dart run bin/mbean.dart add main.bean --narration 午餐 \
  --posting "Expenses:Food 35 CNY" --posting "Assets:Bank:ICBC"
dart run bin/mbean.dart check main.bean
dart run bin/mbean.dart accounts main.bean
dart run bin/mbean.dart txns main.bean

# CLI 输出语言（默认中文，ADR-0025）
dart run bin/mbean.dart --lang en help
MBEAN_LANG=en dart run bin/mbean.dart accounts main.bean
```

CLI 也可编译为单文件可执行：`dart compile exe bin/mbean.dart -o mbean`。

`mbean` 支持中文/英文输出（ADR-0025）：语言解析优先级为 `--lang zh|en|system` >
`MBEAN_LANG` > 统一配置 `~/.master_bean/config.json` 的 `locale.language` > 默认中文；
`system` 按系统语言解析（英文系统用英文，其余回退中文）。命令说明、列表、入账反馈、
脱敏/确认提示与错误文案均随语言切换；退出码保持兼容：成功 0，状态/取消/校验失败 1，
用法、参数、格式与非法语言 64，账本文件不存在 66。

## License

[MIT](LICENSE) © menglingjie
