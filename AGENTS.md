# AGENTS.md

## 项目概述

MasterBean：跨平台（Windows/Linux/macOS/Android/iOS）复式记账软件，兼容 beancount 格式，支持一句话记账。开源协议 MIT，仓库托管 GitHub（公开，owner: menglingjie）。

## 技术栈与结构

- UI：Flutter（stable，当前 3.50.1），根目录即 Flutter app 工程，pub 包名 `master_bean`
- 账本核心：`packages/core`（pub 包名 `master_bean_core`），纯 Dart，禁止依赖 Flutter，保证可独立测试、未来可复用
- CLI：`packages/cli`（pub 包名 `master_bean_cli`，可执行名 `mbean`），与 Flutter UI 并列前端（ADR-0003），账本逻辑只放 core
- 根工程与 CLI 均通过 path 依赖引用 core；两个 package 均为 `publish_to: none`
- 文档：`docs/adr/`（架构决策）、`docs/release/<tag>.md`（发布说明，CI 读取）、`docs/progress/`（本地进度日志，2026-12-06 起已加入 `.gitignore`，不再入库，仅本机留存）
- CI：`.github/workflows/release.yml`，推送 `v*` tag 触发：强制测试（UI/core/cli）→ Linux/Windows/macOS 构建 GUI 与 CLI → 自动上传 GitHub Release；Flutter 版本固定 3.50.1

## 本机环境

- Flutter SDK 安装在 `~/sdk/flutter`（未加入全局 PATH），命令使用 `~/sdk/flutter/bin/flutter`
- Dart 随 Flutter：`~/sdk/flutter/bin/dart`
- GitHub CLI：`~/sdk/gh_2.106.1_linux_amd64/bin/gh`
- git 用户：meng lingjie <meng_lingjie@hotmail.com>；GitHub 用户名 `menglingjie`，推送走 SSH

## 常用命令

```bash
~/sdk/flutter/bin/flutter pub get
~/sdk/flutter/bin/flutter test
~/sdk/flutter/bin/flutter analyze
~/sdk/flutter/bin/flutter run -d linux
```

## 工作约定

1. **留痕**：每次工作结束（或中断前）在 `docs/progress/` 写/更新当日日志：完成内容、下一步、遗留问题（2026-12-06 起该目录仅本地留存，不提交）；重要技术决策在 `docs/adr/` 新增 ADR（编号递增，格式见已有文件）
2. **提交**：语义化提交（`feat:` / `fix:` / `docs:` / `test:` / `chore:` / `refactor:`），小步提交；里程碑完成后更新 README 里程碑状态
3. **核心库**：复式校验、beancount 解析/序列化等逻辑放 `packages/core`，UI 层只做展示与交互
4. **beancount 兼容**：只实现明确的子集（见 ADR），遇到不支持的指令必须保留原文、不丢数据
5. **AI 记账**：LLM 只输出结构化交易草稿（JSON），由核心逻辑校验并补全借贷，用户确认后才写入账本；禁止 LLM 直接生成文本落盘
6. **测试**：核心库逻辑必须有单元测试；修改后运行 `flutter test` / `dart test` 验证
