# ADR-0010: 启动时自动检查新版本

- 日期：2026-12-09
- 状态：已接受

## 背景

应用已经通过 GitHub Releases 发布各平台安装包，但用户只能主动访问仓库判断是否
有更新。需要让 GUI 自动发现新版本，同时不能让网络故障影响账本恢复和记账，也不
在不同平台上引入不可靠、未经用户确认的自动替换安装行为。

## 决策

1. **启动后检查一次**：GUI 首帧完成后异步查询
   `GET https://api.github.com/repos/menglingjie/master-bean/releases/latest`。
   网络请求不参与启动阻塞；每次进程启动最多检查一次。
2. **读取真实应用版本**：通过 `package_info_plus` 获取打包版本，避免在 Dart 代码中
   再维护一份容易漏改的当前版本号。使用 `pub_semver` 比较语义化版本，兼容 Release
   tag 的 `v` 前缀；仅服务端版本更高时提示，同版或更旧不提示。`releases/latest`
   本身只返回最新正式版，不包含草稿和预发布版。
3. **只提示并打开下载页**：发现更新时展示当前/最新版本与 Release notes，用户可
   关闭或通过 `url_launcher` 在系统浏览器打开对应 Release。应用不自动下载、校验或
   安装更新，下载与安装仍由用户确认。
4. **失败静默降级**：离线、超时、GitHub API 限流及非法响应不弹错误、不影响账本；
   启用诊断日志时记录 `update.check_failed`，下次启动自然重试。连接、响应及正文
   读取分别设置 10 秒超时。
5. **最小数据访问**：请求只包含 GitHub API 所需 Accept/User-Agent 等 HTTP 头，不上传
   账本、LLM 配置或其他用户数据，也不需要 GitHub Token。
6. **平台配置**：Android 复用现有 `INTERNET` 权限，并声明打开 HTTPS 浏览器页面所需
   的 package visibility；macOS 已有 network client entitlement。

## 理由

- 复用唯一发布事实来源 GitHub Releases，不需要额外更新服务器。
- 首帧后异步执行与失败静默保证更新功能永远不会成为记账主流程的新故障源。
- 浏览器下载比跨平台自动安装简单、安全，也兼容当前手动覆盖安装流程。

## 后果

- 匿名 GitHub API 有访问频率限制，限流时本次检查会跳过，不保证每次启动都成功。
- 本功能仅覆盖 Flutter GUI；CLI 不发起更新检查。
- 自动下载安装、按平台选择资产、签名校验及后台定期检查不在本次范围内。
