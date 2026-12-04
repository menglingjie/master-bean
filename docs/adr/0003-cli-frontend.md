# ADR-0003: 增加 CLI 前端，与 Flutter UI 并列

- 日期：2026-12-04
- 状态：已接受

## 背景

用户在 M2 开始前提出：除 GUI 外希望提供 CLI。beancount 生态用户习惯命令行与脚本化操作，CLI 也便于自动化测试与远程/服务器场景使用。

## 决策

1. 新增 `packages/cli`（pub 包名 `master_bean_cli`，可执行名 `mbean`），纯 Dart，仅依赖 `master_bean_core` 与 `args`
2. CLI 与 Flutter UI 是并列前端，**所有账本逻辑只放 `packages/core`**，CLI/UI 不得各自实现解析或平衡逻辑
3. M2 范围命令：
   - `mbean accounts <file>`：列出 open 的账户
   - `mbean txns <file>`：列出交易
   - `mbean add <file> --date ... --narration ... [--payee ...] --posting "Account amount CUR" --posting "Account"`：追加交易，金额留空自动平衡
   - `mbean check <file>`：校验非 complex 交易的复式平衡，complex 交易跳过并提示
4. 发布形态：`dart compile exe` 产出各平台单文件可执行；安装与分发方式后续里程碑再定
5. M3 的一句话记账同时接入 CLI（`mbean add "午饭 35 元"`）与 UI

## 理由

- 核心库零 Flutter 依赖，CLI 边际成本低
- CLI 可作为核心的端到端测试工具，验证真实文件读写流程

## 后果

- 需维护 CLI 参数解析与输出格式；Windows/macOS/Linux 可执行文件需分别编译
