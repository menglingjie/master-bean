# 2026-12-04 M2 桌面最小可用 + CLI

## 目标

M2：Flutter 桌面 UI（账户列表、交易列表、手工复式记账、文件打开/保存）；应用户要求新增 CLI 前端（ADR-0003）。

## 已完成

### 环境

- 用户已安装 Linux 桌面构建依赖（clang/cmake/ninja/gtk3 等），`flutter build linux --debug` 通过（空模板与新 UI 代码均验证）

### CLI（packages/cli，可执行名 mbean）

- `mbean accounts <file>`：open 账户列表，标注已关闭
- `mbean txns <file>`：交易列表，complex 交易标记
- `mbean add <file> [--date] [--payee] [--narration] --posting ...`：追加交易，文件不存在则创建，空金额自动平衡，日期默认今天
- `mbean check <file>`：复式平衡校验，complex 跳过，不平衡退出码 1；参数错误 64
- 7 个集成测试全过（含临时目录真实文件读写、stdout 捕获）；真实命令行 smoke 通过

### Flutter UI（根工程）

- `lib/ledger_controller.dart`：ChangeNotifier 状态（文档/路径/dirty），账本逻辑全部委托 core
- `lib/ui/ledger_home_page.dart`：NavigationRail（交易/账户）、交易 ExpansionTile 列表（倒序）、账户列表（关闭标记）、新建/打开/保存/另存为
- `lib/ui/transaction_editor.dart`：记账对话框（日期/payee/摘要 + 动态 posting 行，留空一行金额自动平衡）
- 2 个 widget 测试全过：完整"记账→自动平衡→保存文件→core 重新解析验证"端到端；账户页展示
- `flutter analyze` 零问题（按 Flutter 3.50 规范使用 `package:material_ui` 替代弃用的 `flutter/material.dart`）

## 修复记录

- pubspec path 依赖警告 → core/cli 均加 `publish_to: none`

## 验收结论

M2 达成：GUI 与 CLI 均能手工记一笔并落盘为合法 beancount；core 23 测试 + CLI 7 测试 + UI 2 测试全绿。

## 下一步（M3 一句话记账）

1. core 或独立 package 增加自然语言解析管线：本地规则（金额+日期+账户映射+摘要）优先
2. 可选 OpenAI 兼容 API（JSON 结构化草稿），配置方式：环境变量/配置文件，禁止直接落盘，需确认
3. CLI 接入：`mbean add "午饭 35 元"` 交互确认；UI 接入一句话输入框 + 草稿预览
4. 先写 ADR-0004（解析管线与 LLM 输出 schema）

## 遗留

- 文件打开/保存目前是"路径输入对话框"，后续换原生文件选择器（如 file_picker，Linux 需 zenity）
- 交易添加后需手动保存（dirty 标记）；后续可加自动保存选项
- CLI 分发（编译产物发布到 GitHub Releases）待后续里程碑
- Android toolchain 未配置（M4）；iOS 需 Mac（最后）
