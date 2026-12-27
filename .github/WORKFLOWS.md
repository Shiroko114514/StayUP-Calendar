# GitHub Actions 工作流

## 入口

| 工作流 | 触发方式 | 作用 |
|---|---|---|
| CI | Push、Pull Request、手动 | 锁定依赖，静态分析，运行测试；不修改版本或发布 |
| Release | 默认分支手动运行 | 预留版本、检查代码、构建签名 APK、发布 GitHub Release，可选同时构建 IPA 并上传 TestFlight |

## 版本与提交

- Flutter SDK 统一为 3.50.4，Java 17，Android SDK 36；Gradle/AGP 版本由仓库中 Android 配置决定。依赖通过 `flutter pub get --enforce-lockfile` 严格锁定。
- 静态分析阻止 error 和 warning，现有 SDK 弃用 info 暂不阻止发布；全部 Flutter 测试仍需通过。
- Release 支持 X.Y.Z 或 vX.Y.Z；为空时递增 patch。iOS 仅使用纯数字 X.Y.Z；Android 保留提交 SHA 后缀。
- Release 同一默认分支的发布任务串行排队。版本预留作为 Release 的内部 job，从最新默认分支预留版本并提交 pubspec.yaml，之后所有步骤使用返回的完整提交 SHA。
- build number 必须大于 pubspec.yaml 中的当前值且不超过 2100000000；Release 不能复用已有 tag。手动指定版本可低于 pubspec 中预留的版本（例如纠正未成功发布的版本）；此时会提示确认该版本能够从实际已发布版本升级，但 build number 仍须递增。
- pubspec 中预留的版本可能与实际已公开的 Release 或历史 Git tags/CHANGELOG 不一致。工作流不会擅自迁移版本历史，也不会覆盖已经存在的 tag。正式发布前请确认需要的版本号。
- GitHub Actions 需要有权限向默认分支推送版本提交。如果分支保护拒绝 bot 推送，预留阶段会失败而不会绕过保护；需调整仓库保护规则或改用人工合并版本 PR 的发布策略。

## 签名与分发

Android 现有三个 Secrets 保持不变：ANDROID_KEYSTORE_BASE64、ANDROID_STORE_PASSWORD、ANDROID_KEY_ALIAS。三个值都必须配置。沿用 v0.2.2 的签名方式，密钥库和私钥均使用 ANDROID_STORE_PASSWORD，忽略旧的 ANDROID_KEY_PASSWORD。编译前验证私钥能否签名，打包后核对 APK 签名证书的 SHA-256 指纹是否与 v0.2.2 一致。

iOS 继续使用 IOS_DISTRIBUTION_CERT_BASE64、IOS_DISTRIBUTION_CERT_PASSWORD、IOS_APPSTORE_PROFILE_BASE64、IOS_TEAM_ID。IOS_APPSTORE_PROFILE_NAME 可选，留空时从描述文件自动提取，填写时会检查一致性。工作流同时检查 bundle ID、有效期与 App Store 分发类型，并仅在 CI 中配置 Runner Release 的手动签名。TestFlight 使用 APPSTORE_ISSUER_ID、APPSTORE_API_KEY_ID、APPSTORE_API_PRIVATE_KEY。

默认只构建 Android APK，跳过 iOS 和 TestFlight。手动运行时勾选 `include_ios` 可恢复双平台发布，此时 IPA 构建失败也会阻止发布。

所有选中平台的安装包验证、上传成功后，先创建 GitHub 草稿，再上传 APK 和 SHA256SUMS，最后公开。IPA 不公开，只保留在 Actions artifacts 并上传 TestFlight。Android 混淆符号保留 90 天，可额外下载长期归档。

## 失败处理

- 已成功推送的版本预留不会回滚，因此失败的构建也可能消耗 build number。
- 优先使用 GitHub Actions 的 **Re-run failed jobs**，继续使用同一次提交和编号；不要随意重跑全部任务。若代码需要修复，合并修复后再启动一次分发，未发布的同版本可手动指定并使用更高的 build number。
- 发布阶段中断时，只会恢复当前 run 自己建立的草稿；不会覆盖其他草稿、tag 或正式 Release。
- TestFlight 失败不影响已公开的 GitHub APK，可重跑失败任务；若 App Store Connect 已接收该 build，请先在 App Store Connect 核对状态，不要重复上传。
- CI 不使用签名 Secrets。GitHub Release 和版本预留是仅有的 contents: write 阶段。
