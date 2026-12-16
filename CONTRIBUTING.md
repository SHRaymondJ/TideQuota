# 参与开发 · Contributing

## 中文

欢迎用中文或英文提交问题和改进。普通故障请说明版本、安装方式、复现步骤和实际结果。可能涉及账号泄露或代码执行的问题，请先阅读 [安全报告指引](SECURITY.md)。

### 本地验证

使用 Apple 芯片 Mac、macOS 26 或更高版本，以及带 macOS 26 或更新 SDK 的完整 Xcode。在项目根目录运行以下命令。

```sh
bash Tests/run.sh
bash build.sh
```

第一条命令使用模拟客户端和虚构读数，覆盖服务查询、切号、刷新策略、阈值提醒、趋势估算和更新签名校验，无需登录。第二条命令构建应用和小组件，并验证本机签名。产物位于 `build/Derived/Build/Products/Release/TideQuota.app`。本机签名只用于开发测试，发布前需另行评估分发签名与公证。

如需额外诊断，手动运行 `bash Tests/run.sh --live`。该选项会在离线测试后尝试调用已安装的真实客户端，沿用其登录状态，可能联网。它只显示状态和耗时，不能替代实际切号测试，也无需在贡献前运行。CI 禁止使用此选项。

### 安装器与发版

运行 `bash Tests/install.sh` 做离线检查。把从 GitHub Release 下载的正式 DMG 路径作为参数传入，还可在临时目录测试校验、首次安装、重复安装和已损坏的小组件。重新打包的镜像可能有不同的摘要。

应用内更新使用与最终 DMG 配套的 `.dmg.sig` 独立签名。用同一份镜像生成和核对 `.sha256`、`.sig`，将三者放在同一稳定版发布页。更换镜像后重新生成并核对。签名私钥留在发布环境。离线测试用临时密钥，勿把私钥放进仓库或测试日志。

签名时将环境变量 `TIDE_SIGNING_KEY` 设为仓库外现有密钥文件的路径。示例命令为 `swift Tools/SignRelease.swift sign "$TIDE_SIGNING_KEY" "../TideQuota-2.1.0-macOS.dmg"`。核对输出的公钥与应用内置公钥一致。请勿为日常发布重新生成密钥。

正式镜像发布后，更新 `install.sh` 中的版本号、镜像 SHA-256 和应用及小组件各自两种架构的代码哈希。同步更新两份 README 的下载链接和 `AGENTS.md` 中的版本链接及脚本摘要。用新镜像重跑测试，确认从仓库链接安装的流程也能通过。

标签触发 GitHub Actions 构建。请从正式发布页下载最终镜像，核对摘要并在本地签名。将公开的 `Docs/Signatures/TideQuota-<版本>-macOS.dmg.sig` 和安装器校验值一起提交到 `main`。签名工作流会用该标签内的公钥验证线上镜像，校验通过后才会添加签名附件。它不会覆盖已有附件。

### 提交变更

- 每次围绕一个问题修改。涉及额度解析或账号切换时，补一个能复现问题的离线用例，并确认退出或切换后不会显示上一账号的读数。
- 改动交互时，保留原中号组件类型 `TideRemaining`。在通知中心核对中号排序、小号分别固定不同服务、原地刷新和点击打开详情。验证旧组件升级后仍可用，并区分离线渲染和实机检查。
- 改动提醒、历史或更新流程时，检查缓存与缺失周期不会触发提醒，切号后看不到旧趋势，关闭每天检查后不再发起自动查询。只在可丢弃的测试副本上验证更新交换和启动失败恢复。
- 请使用虚构样本。提交前检查差异，排除个人配置、真实用量、凭据和签名私钥。普通分支检查只测试与构建。

## English

Issues and pull requests are welcome in English or Chinese. Include versions, installation method, steps and observed behavior in bug reports. For possible account exposure or code execution, read [Security](SECURITY.md) first.

### Local checks

Use an Apple silicon Mac with macOS 26 or later and a full Xcode installation containing the macOS 26 SDK or newer. From the project root, run `bash Tests/run.sh` followed by `bash build.sh`.

The offline suite uses synthetic clients and readings to cover providers, account changes, refresh policy, alerts, forecasts and update signature checks. It requires no sign-in. The build compiles the app and its widgets, then verifies the local ad hoc signature. The result is `build/Derived/Build/Products/Release/TideQuota.app`. Distribution signing and notarization are separate steps.

For optional local diagnostics, run `bash Tests/run.sh --live`. After the offline checks it invokes available clients with their existing sign-ins and may contact their services. It reports status and timing only. This cannot verify a real account switch. CI rejects this option.

### Installer and release updates

Run `bash Tests/install.sh` for offline checks. To exercise verification, installation, repeat runs and a damaged widget in a temporary directory, pass the path of the exact DMG from GitHub Releases. Rebuilt images may have a different digest.

The in-app updater needs a detached `.dmg.sig` signature over the final DMG. Generate and verify both the `.sha256` and `.sig` from that exact file and attach all three assets to the same stable release. Repeat this if the image changes. Keep private signing keys in the release environment. Offline tests use temporary keys. Keep private keys out of the repository and test logs.

Set `TIDE_SIGNING_KEY` to the path of the existing private key outside the checkout. For example, run `swift Tools/SignRelease.swift sign "$TIDE_SIGNING_KEY" "../TideQuota-2.1.0-macOS.dmg"`. Match its public key output against the embedded key. Do not generate a new key for an ordinary release.

After publishing a release, update the version, DMG SHA-256 and four code hashes in `install.sh`. Use `codesign -d --arch arm64 --verbose=4 "$bundle"` and repeat with `x86_64` for the app and widget. Take the `CandidateCDHashFull sha256` values. Update both README download links and the release link in `AGENTS.md`. Set its `expected` value from `shasum -a 256 install.sh`. Run the release image tests and verify the URL-only instructions again.

The tag triggers a GitHub Actions build. Download the final image from the release, verify its checksum, then sign it locally. Commit the public detached signature at `Docs/Signatures/TideQuota-<version>-macOS.dmg.sig` together with the installer pins to `main`. The signature workflow verifies the online image against the public key in the tagged source before attaching the signature. It cannot overwrite existing assets.

### Sending changes

- Keep changes focused. For provider or account changes, add a reproducible offline example and check that switching accounts or signing out clears the previous quota.
- Preserve the existing `TideRemaining` medium widget kind. In Notification Center, check upgrades with an existing widget, medium ordering, pinned services on separate small widgets, in-place refresh and opening details. Distinguish rendered previews from tests on a Mac.
- For alerts, history or updates, verify that cached and incomplete readings skip alerts, switching accounts clears the old trend and disabling daily checks stops automatic requests. Test app swaps and launch failure recovery only on disposable copies.
- Use fictional examples. Review your diff for personal settings, real usage, credentials and private signing keys. The regular CI workflow only tests and builds.
