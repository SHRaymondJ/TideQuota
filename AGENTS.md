# Installing TideQuota on a user's Mac · 安装潮汐额度

Follow this guide only when the user asks to install TideQuota. For a review or a coding task, see [CONTRIBUTING.md](CONTRIBUTING.md). Never install on a remote development machine when the user wants the widget on their own Mac.

仅在用户要求安装时操作。请在用户实际使用的 Mac 上运行。安装后需要用户确认系统提示，并在通知中心添加小组件。[中文使用说明](README.zh-CN.md#安装到通知中心)

Stay within the user's request. Leave macOS prompts, sign-in, widget selection and notification permissions to the user. Do not choose **Update & restart**, replace an existing installation or change automatic checks without authorization for that action.

只执行用户已授权的操作。系统提示、登录、选择小组件和通知权限由用户本人处理。没有相应授权时，不点“更新并重启”，不替换已安装的应用，不改自动检查设置。

## Install the release

Use the logged-in user's account on **macOS 26+** (Apple silicon or Intel). No administrator access, Git, Xcode, package manager or provider credentials are needed. The installer targets `~/Applications/TideQuota.app` and also checks `/Applications`. It never replaces an existing app.

1. Use the installer and matching instructions from the same revision of `main`. Archived tags may pin the previous release. Check that the source is [SHRaymondJ/TideQuota](https://github.com/SHRaymondJ/TideQuota). Read [install.sh](install.sh) before running it. The digest below detects a changed download. It relies on your trust in this repository.
2. If you already have a trusted checkout of `main`, run `/bin/bash install.sh --check --json`. On success run `/bin/bash install.sh --json`. Append `--launch` only if the user asked to open the app. Repeat the first command to verify the result.
3. If you only have the GitHub URL, use the equivalent block below. Change `action=install` to `action=launch` for **install and open**, or to `action=check` for a preflight only. The preflight itself is offline once the script is present.

```bash
(
  set -eu
  action=install
  expected=0e4c090c5991006e96a74546cc973c96f3399714e4e24ddc8370e4957c8cb1c1
  work=$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/TideQuota-agent.XXXXXXXX")
  trap '/bin/rm -f "$work/install.sh" && /bin/rmdir "$work"' EXIT
  /usr/bin/curl -q --fail --silent --show-error --location --retry 2 \
    --proto '=https' --proto-redir '=https' --connect-timeout 15 --max-time 60 \
    -o "$work/install.sh" https://raw.githubusercontent.com/SHRaymondJ/TideQuota/main/install.sh
  actual=$(/usr/bin/shasum -a 256 < "$work/install.sh")
  if [ "${actual%% *}" != "$expected" ]; then
    echo "Installer digest mismatch. Stop and check the official repository." >&2
    exit 6
  fi
  /bin/bash "$work/install.sh" --check --json
  case "$action" in
    check)   exit 0 ;;
    install) /bin/bash "$work/install.sh" --json ;;
    launch)  /bin/bash "$work/install.sh" --launch --json ;;
    *)       exit 2 ;;
  esac
  /bin/bash "$work/install.sh" --check --json
)
```

## Read the result

Each installer invocation prints one JSON object on stdout with `status`, `version`, `path` and `message`. Diagnostics go to stderr. Stop on any nonzero exit. The last check must report `already_installed` before you claim the app is installed.

| Exit | Status | Action |
| --- | --- | --- |
| 0 | `ready` | Compatible Mac, no copy found. Installation is still pending. |
| 0 | `installed` or `already_installed` | Verified release at the returned path. No replacement needed. |
| 0 | `verified` | Only the image was checked with `--verify-only`. |
| 2 or 3 | `invalid_arguments` or `unsupported` | Check `--help` or explain the platform requirement. |
| 4 | `conflict` | Report the existing copy or directory issue. Do not remove it, launch it, change permissions or use `--dest` to work around the conflict. |
| 5 or 6 | `download_failed` or `verification_failed` | Retry a transient download error. Stop on a digest or signature failure. Never skip verification. |
| 7 or 8 | `install_failed` or `launch_failed` | Report the message and run `--check` to see if a verified copy exists. |

The installer checks the [v2.1.1 disk image](https://github.com/SHRaymondJ/TideQuota/releases/tag/v2.1.1) SHA-256, bundle IDs, versions and signed code hashes for both architectures of the app and widget. To use an existing official 2.1.0 download, add `--dmg "/absolute/path/to/file.dmg"` to the install or verify command only.

## Existing installations · 已有安装

Report the version you actually verified. A 2.0.x installation needs a [one-time manual upgrade](README.md#updating-tidequota) before it can use in-app updates. Keep its medium widget. Do not bypass an installer conflict by copying over the app. From 2.1.0, the app checks GitHub Releases daily by default. Downloading an update requires a separate choice. Custom or read-only installations use the manual route.

按实际核验的版本报告结果。2.0.x 用户需要先[手动升级一次](README.zh-CN.md#升级潮汐额度)，已有中号组件可以保留。安装器报告冲突时，不得直接覆盖旧版。从 2.1.0 起默认每天向 GitHub Releases 查询新版，下载更新仍需单独选择。定制版本或只读位置需手动升级。

If 2.1.0 times out downloading 2.1.1, point to the verified manual upgrade steps. The longer download limit takes effect after installing 2.1.1. Keep any existing app in place unless explicitly authorized to upgrade it.

如果 2.1.0 下载 2.1.1 超时，请按手动升级说明校验安装包。延长下载时限的修复在装好 2.1.1 后生效。未经明确授权升级，请保留现有应用。

## If macOS blocks first launch · 首次打开被拦截

Report **installed**, **opened** and **widget added** separately. `--launch` only requests an open. If macOS refuses or the user reports a warning, pause and identify the actual alert. Verify the installed copy with `--check --json` and use the returned path. Never launch an unknown copy. The official installer checks the download automatically. For a manual install, see the [verification instructions](README.md#install).

- **Stop** for an uncertain source, a failed check, a damaged app, malware or a warning about harm to the computer. Keep the app blocked. Never suggest **Open Anyway** for these cases.
- **Internet download confirmation** — Let the user check the name and choose **Open** if they trust the verified app.
- **Apple cannot verify the developer or check for malware** — Explain that this build is ad hoc signed and has no Apple notarization. Only if the user trusts the verified copy, guide them to dismiss the alert, open **Apple menu → System Settings → Privacy & Security → Security**, check that **TideQuota** is named, then click **Open Anyway** and confirm **Open** if asked. The button is available for about an hour after a blocked attempt. If missing, have the user open the installed copy once more and check again. If it stays missing, stop. On managed devices, refer them to their administrator.
- Leave all approvals and authentication to the user in macOS. Never click security prompts, collect passwords, strip quarantine, disable Gatekeeper or change permissions. Wait for confirmation before claiming launch success. [Apple’s alert guide](https://support.apple.com/en-us/102445)

**给中文用户的说明**

先核对提示原文和安装路径。分别说明是否已安装、是否已打开、是否已添加小组件。请求打开成功后，如果用户看到拦截提示，先暂停。已装有验证通过的 2.0.x 时，请保留应用、说明实际版本并提供[新版手册](Docs/TideQuota-Guide.pdf)。脚本自动校验安装包，手动安装请按[中文步骤](README.zh-CN.md#安装到通知中心)核验。

- **来源不明、校验失败、已损坏、将损坏电脑或检测到恶意软件**时，停止操作，保留拦截，不引导放行。
- **只问是否打开从互联网下载的应用**时，由用户核对应用名称，确认信任后自行点“打开”。
- **无法验证开发者或 Apple 无法检查是否包含恶意软件**时，说明本版使用临时签名，未经 Apple 公证。只有已校验且用户信任时，才引导本人关闭提示，前往**苹果菜单 → 系统设置 → 隐私与安全性 → 安全性**，核对是 TideQuota（潮汐额度），点**仍要打开**。若再次询问，点“打开”。按钮通常在尝试打开后约一小时内可见。找不到时，请用户从已安装的位置再打开一次并重新查看。若仍无按钮，停下并建议受管理设备的用户联系管理员。
- 确认和身份验证由用户在系统窗口自行完成。不得代点、索要密码、移除隔离标记、关闭系统安全保护或更改权限。等用户确认已打开后再继续。[Apple 安全提示说明](https://support.apple.com/zh-cn/102445)

## Finish with the user

- Ask the user to open the app once, click the clock → **Edit Widgets** → **TideQuota** → **+** → **Done**. In Chinese, use “点右上角的时间 → 编辑小组件 → 搜索潮汐额度 → 点 ＋ → 完成”。
- For a small widget, add **TideQuota · Single**, then Control-click → **Edit Widget** and select the service. For medium, **Settings → Widgets** controls visibility and order. 小号选“潮汐额度 · 单项”，右键点“编辑小组件”固定一家服务。中号在“偏好设置 → 小组件”调整显示和顺序。
- If the user asks to verify setup after opening the verified app, run `"$app/Contents/MacOS/TideQuota" --widget-status` with `app` set to the verified bundle path. Exit 0 means at least one supported widget is configured, 2 means none, 1 or 3 means unknown. Builds from 2.0.x count medium widgets only. This does not tell you which screen it is on.
- One signed-in provider is enough. Let the user handle sign-in and any [Claude Code folder trust prompt](README.md#one-time-claude-code-setup). Never request credentials or access to Documents or Full Disk Access.
