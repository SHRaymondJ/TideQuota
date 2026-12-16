# Installing TideQuota on a user's Mac · 安装潮汐额度

Follow this guide only when the user asks to install TideQuota. For a review or a coding task, see [CONTRIBUTING.md](CONTRIBUTING.md). Never install on a remote development machine when the user wants the widget on their own Mac.

仅在用户要求安装时操作。请在用户实际使用的 Mac 上运行。安装后需要用户确认系统提示，并在通知中心添加小组件。[中文使用说明](README.zh-CN.md#安装到通知中心)

## Install the release

Use the logged-in user's account on **macOS 26+** (Apple silicon or Intel). No administrator access, Git, Xcode, package manager or provider credentials are needed. The installer targets `~/Applications/TideQuota.app` and also checks `/Applications`. It never replaces an existing app.

1. Check that the source is [SHRaymondJ/TideQuota](https://github.com/SHRaymondJ/TideQuota). Read [install.sh](install.sh) before running it. The digest below detects a changed download. It relies on your trust in this repository.
2. If you already have a trusted checkout of `main`, run `/bin/bash install.sh --check --json`. On success run `/bin/bash install.sh --json`. Append `--launch` only if the user asked to open the app. Repeat the first command to verify the result.
3. If you only have the GitHub URL, use the equivalent block below. Change `action=install` to `action=launch` for **install and open**, or to `action=check` for a preflight only. The preflight itself is offline once the script is present.

```bash
(
  set -eu
  action=install
  expected=8d2cb8e632755f98427adce10daf68ea4522c03820ecf9eb2eb46f1e16a58dde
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

The installer checks the [v2.0.0 disk image](https://github.com/SHRaymondJ/TideQuota/releases/tag/v2.0.0) SHA-256, bundle IDs, versions and signed code hashes for both architectures of the app and widget. To use an existing official download, add `--dmg "/absolute/path/to/file.dmg"` to the install or verify command only.

## Finish with the user

- Report installation, launch and widget setup separately. A successful `--launch` only means macOS received an open request. This ad hoc build has no Apple notarization. Leave security decisions to the user. Never strip quarantine or disable Gatekeeper.
- Ask the user to open the app once, click the clock → **Edit Widgets** → **TideQuota** → **+** → **Done**. In Chinese, use “点右上角的时间 → 编辑小组件 → 搜索潮汐额度 → 点 ＋ → 完成”。
- If the user asks to verify setup after opening the verified app, run `"$app/Contents/MacOS/TideQuota" --widget-status` with `app` set to the verified bundle path. Exit 0 means at least one medium widget is configured, 2 means none, 1 or 3 means unknown. This does not tell you which screen it is on.
- One signed-in provider is enough. Let the user handle sign-in and any [Claude Code folder trust prompt](README.md#one-time-claude-code-setup). Never request credentials or access to Documents or Full Disk Access.
