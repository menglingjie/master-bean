# ADR-0006: Android 固定发布签名

- 日期：2026-12-06
- 状态：已接受

## 背景

v0.3.0–v0.3.2 的 Android release 构建直接使用 `debug` 签名。GitHub Actions 每次在新的临时构建机上运行，并生成不同的 debug 私钥，因此各版本 APK 的签名证书不同。Android 要求同一应用的新旧版本证书一致，导致覆盖安装失败，只能卸载后安装。

已发布 APK 使用的临时私钥没有保存，无法追溯或恢复；新密钥不能替代旧密钥通过 Android 的签名校验。

## 决策

1. 使用独立、长期有效的 PKCS12 发布密钥库为 release APK 签名，不再使用 CI 临时 debug 密钥。
2. 私钥与口令只保存在维护者的私密备份和 GitHub Actions Secrets 中；`android/key.properties` 与密钥库均保持 Git 忽略，不进入公开仓库。
3. CI 从 Secrets 还原密钥库并生成 `android/key.properties`；缺少任一签名配置时立即失败，禁止静默退回 debug 签名。
4. 将公开发布证书的 SHA-256 指纹记录在 `android/release-cert.sha256`。每次构建后用 `apksigner` 校验 APK，证书变化时拒绝发布，避免误换密钥再次破坏升级链路。
5. 本地存在 `key.properties` 时使用同一发布密钥；未配置的本地 release 构建仍可使用 debug 签名，便于开发。本地 APK 与 GitHub Release APK 之间不保证直接覆盖安装。

## 迁移与后果

- 从 v0.3.0–v0.3.2 或其他旧 debug 签名包升级到固定签名版本时，由于旧私钥不可恢复，仍需**最后一次卸载旧版**。卸载前应备份账本，并记录需要保留的应用配置。
- 从固定签名版本开始，后续 GitHub Release APK 可直接覆盖升级，应用数据保留。
- 发布私钥和口令必须长期安全备份；丢失或更换会再次使用户无法覆盖升级。确需轮换时必须同步更新证书指纹并明确提供迁移方案。
