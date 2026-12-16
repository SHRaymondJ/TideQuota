# TideQuota

**See your remaining Codex, Claude and Antigravity quotas in macOS Notification Center.**

[简体中文](README.zh-CN.md) · [Bilingual guide (PDF)](Docs/TideQuota-Guide.pdf) · [What’s new](CHANGELOG.md)

[Download for macOS](https://github.com/SHRaymondJ/TideQuota/releases/download/v2.0.0/TideQuota-2.0.0-macOS.dmg) · [Releases](https://github.com/SHRaymondJ/TideQuota/releases)

**Install with an AI agent** · [Agent instructions](AGENTS.md) · [Review the installer](install.sh)

Send this to an agent that can run commands on your Mac.

> Please install and open TideQuota on this Mac. Follow AGENTS.md at https://github.com/SHRaymondJ/TideQuota

Requires macOS 26 or later. The agent checks the release and leaves existing copies in place. You review any macOS prompts and [add the widget](#install).

<p align="center">
  <img src="Docs/en/Widget.png" width="344" alt="TideQuota widget with three quota orbs and a Sync button">
</p>

Click **Sync** to refresh in place. Click an orb to see the signed-in account, reset times and individual limits. The widget leaves your menu bar free.

Each orb shows the **lowest remaining percentage** across the provider’s reported windows. If you have 80% left in your five-hour window and 12% left for the week, the orb reads **12%**.

<p align="center">
  <img src="Docs/en/Example.png" width="660" alt="Details with masked account labels, quota windows and separate refresh controls">
  <br><sub>Illustrative data</sub>
</p>

## Install

Requires **macOS 26 or later**. The Universal build includes Apple silicon and Intel. Hardware testing has been on Apple silicon only.

1. Open `TideQuota-2.0.0-macOS.dmg`, drag **TideQuota** into **Applications**, then open it there once.
2. Sign in to each provider you use through the local client listed below. You can use one provider on its own.
3. Click the date and time in the menu bar. At the bottom of Notification Center, click **Edit Widgets**, search for **TideQuota**, click **+**, then **Done**.

This build uses an ad hoc signature and has no Apple notarization. macOS may block the app or its widget. If you cannot verify the download, use the source build below. Keep system security protections enabled.

## Where the numbers come from

| Provider | Required local sign-in | What TideQuota reads |
| --- | --- | --- |
| Codex | ChatGPT login in Codex CLI or a compatible bundled Codex executable | The current account and Codex rate limits from the local app server |
| Claude | Claude Code CLI signed in with a Claude subscription | Account status and the interactive `/usage` view in safe mode |
| Antigravity | Google login in Antigravity CLI (`agy`) | Sign-in status and the Gemini quota group in `agy usage --json` |

TideQuota follows the accounts available to these **local command-line clients**. Browsers, IDEs and T3 sessions may use different accounts. API key billing balances are outside the scope of this widget. A missing client, unsupported output or an unverified identity can leave that provider blank.

### One-time Claude Code setup

TideQuota creates `~/Library/Application Support/TideQuota/Claude` at launch or on the first Claude check. It always runs Claude Code in `--safe-mode` from this dedicated folder to read `/usage`. It does not open recent projects or inspect Claude session files. You do not need to grant access to Documents or enable Full Disk Access.

If Claude Code asks you to trust a folder, follow these steps once.

1. In the **Claude** row of the main window, click **Copy setup command**. Paste it into Terminal and run it. The equivalent command is shown below.

   ```sh
   cd "$HOME/Library/Application Support/TideQuota/Claude" && claude --safe-mode
   ```

2. Review the path and contents before deciding whether to trust **only this folder**. TideQuota never accepts the prompt for you.
3. Exit Claude Code and refresh the Claude row. If you decline, Claude usage may remain unavailable. Codex and Antigravity continue to work independently.

## Refresh and account changes

- Background checks run every **5 minutes** by default. Choose **2, 5 or 10 minutes** in Settings. Results appear independently as each provider responds.
- Account checks run separately. Codex watches for local sign-in file changes about every 12 seconds. Claude and Antigravity check their sign-in status about every 45 seconds and 105 seconds respectively. After switching, confirm the command-line login and click **Refresh all**.
- When the app detects a switch it clears the affected reading and requests a new one. A reading expires at its limiting reset or after 30 minutes, whichever comes first. macOS schedules widget updates, so the widget may lag behind the details window.
- Close the window to keep syncing. **Quit** stops background checks. Launch at login, the desktop card and account label visibility are optional. Choose English, Chinese or the system language in Settings.

## Privacy

Provider clients may contact their own services. TideQuota shares a local snapshot with its widget, including percentages, timestamps, masked labels and hashed account identifiers. It does not store access tokens or full email addresses in that snapshot. Hide account labels before screen sharing and avoid attaching raw logs to issues.

## Build from source

Tested with Xcode 27.3 on Apple silicon. From the repository root, run the offline checks and build the locally signed app.

```sh
bash Tests/run.sh
bash build.sh
```

The app is at `build/Derived/Build/Products/Release/TideQuota.app`. Copy it to **Applications** and open it once before adding the widget.

[Contributing](CONTRIBUTING.md) · [Report a security issue](SECURITY.md) · [MIT License](LICENSE)
