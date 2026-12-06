# 2026-12-06 Android 发布签名修复

## 问题与根因

- Android 安装新版本时提示签名不一致，必须卸载旧版。
- `android/app/build.gradle.kts` 的 release 构建使用 `debug` 签名；GitHub Actions 每台临时构建机都会生成不同 debug 密钥，导致不同 Release APK 的证书不同。
- v0.3.0–v0.3.2 的临时私钥未保存，无法恢复，因此旧版到固定签名版本仍需最后一次卸载。

## 已完成

- 新建长期有效的 RSA 4096 / PKCS12 Android 发布密钥，私钥保存在仓库外 `~/.master_bean/signing/`，权限仅维护者可读写。
- GitHub 仓库已配置 `ANDROID_KEYSTORE_BASE64`、`ANDROID_KEYSTORE_PASSWORD`、`ANDROID_KEY_ALIAS`、`ANDROID_KEY_PASSWORD` 四个 Secrets；密钥与口令未进入 Git。
- Gradle 从 Git 忽略的 `android/key.properties` 加载固定发布签名；本地未配置时保留 debug 构建便利性。
- Release CI 缺少签名 Secret 时直接失败；构建后使用 `apksigner` 对照 `android/release-cert.sha256` 校验最终 APK，防止误换证书。
- 新增 ADR-0006、v0.3.3 发布说明和 README 迁移说明。
- 本地 `flutter build apk --release --split-per-abi` 成功；arm64 APK 的 v2 签名验证通过，实际证书 SHA-256 与固定指纹完全一致。
- CI 实测确认 GitHub Secrets 还原的密钥与本机一致；兼容 Build Tools 37 将 apksigner 输出改为 `V2 Signer: certificate ...` 的新格式，避免解析为空而误报证书不一致。

## 发布与用户迁移

- v0.3.3 已发布：https://github.com/menglingjie/master-bean/releases/tag/v0.3.3
- 发布 CI run 47621813320 全绿；Release APK 实际证书与固定指纹 `e36f570ad85de8582ccd7de17fcc42a5b8111be44f8b80bdb14adcfe544ecdb7` 一致。
- 用户从旧版安装 v0.3.3 前需备份账本与应用配置、卸载旧版；从 v0.3.3 起后续版本可直接覆盖升级。

## 遗留

- 发布私钥和口令需要维护者长期异地安全备份；丢失会再次破坏覆盖升级链路。
- 本地 debug 签名 APK 与 GitHub 固定签名 APK 属于不同签名身份，二者之间仍需卸载切换。
