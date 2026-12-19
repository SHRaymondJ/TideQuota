# TideQuota

**See your remaining Codex, Claude and Antigravity quotas in macOS Notification Center.**

[简体中文](README.zh-CN.md) · [Bilingual guide (PDF)](Docs/TideQuota-Guide.pdf) · [What’s new](CHANGELOG.md)

[Download for macOS](https://github.com/SHRaymondJ/TideQuota/releases/download/v2.1.4/TideQuota-2.1.4-macOS.dmg) · [Blocked on first launch?](#if-macos-blocks-the-first-launch) · [Releases](https://github.com/SHRaymondJ/TideQuota/releases)

**Install with an AI agent** · [Agent instructions](AGENTS.md) · [Review the installer](install.sh)

Send this to an agent that can run commands on your Mac.

> Please install and open TideQuota on this Mac. Follow AGENTS.md at https://github.com/SHRaymondJ/TideQuota

Requires macOS 26 or later. The agent checks the release and leaves existing copies in place. You review any macOS prompts and [add the widget](#install).

<p align="center">
  <img src="Docs/en/Widget.png" width="344" alt="Three quota orbs with reset countdowns and a Sync button">
  <img src="Docs/en/Single.png" width="164" alt="Small pinned widget showing both quota windows">
</p>

The timer under each orb shows **time until reset**. For example, `3d 20h` means three days and twenty hours left. A dash means the service has not reported a reset time. On the small widget, each row has its own timer.

Click **Sync** to refresh in place. Click an orb to see the signed-in account, reset times and individual limits. The widget leaves your menu bar free.

Each orb shows the **lowest remaining percentage** across the provider’s reported windows. If you have 80% left in your five-hour window and 12% left for the week, the orb reads **12%**. A positive balance below 1% reads **&lt;1%**. A balance above 99% but below full reads **&gt;99%**.

<p align="center">
  <img src="Docs/en/Example.png" width="660" alt="Details with masked account labels, quota windows and separate refresh controls">
  <br><sub>Illustrative data</sub>
</p>

## Install

Requires **macOS 26 or later**. The Universal build includes Apple silicon and Intel. Hardware testing has been on Apple silicon only.

1. Get the DMG and its [checksum file](https://github.com/SHRaymondJ/TideQuota/releases/download/v2.1.4/TideQuota-2.1.4-macOS.dmg.sha256) from the [2.1.4 release](https://github.com/SHRaymondJ/TideQuota/releases/tag/v2.1.4). Keep them together. In Terminal, run this command in that folder. Continue only if the image name is followed by `OK`. The official agent installer checks the image automatically.

   ```sh
   shasum -a 256 -c TideQuota-2.1.4-macOS.dmg.sha256
   ```

2. Open the DMG, drag **TideQuota** to **Applications**, then open the installed copy. If an agent installed it, use the path it reported, usually `~/Applications/TideQuota.app`. For warnings, see [If macOS blocks the first launch](#if-macos-blocks-the-first-launch).
3. Sign in through the local clients listed below. You can use just one provider.
4. Click the date and time in the menu bar. At the bottom of Notification Center, click **Edit Widgets**, search for **TideQuota**, click **+**, then **Done**.

### If macOS blocks the first launch

This build is ad hoc signed and has no Apple notarization. A matching checksum confirms that the file matches the release. Read the exact alert before deciding whether to open it.

> **Stop** if the source is uncertain, verification fails, or macOS reports damage, malware or that the app will damage your computer. Check the official release. If the warning persists, keep the app blocked and [report it](SECURITY.md).

- **An app downloaded from the internet** — If macOS simply asks whether to open it, check the name, source and verification result. Choose **Open** only if you trust it.
- **Developer cannot be verified** or **Apple cannot check for malicious software** — Only if you verified the official download and trust it, you can make an exception for this app.

1. Dismiss the alert. Go to **Apple menu → System Settings → Privacy & Security** and scroll to **Security**.
2. Check that the blocked app is **TideQuota**. Click **Open Anyway**. If asked again, check the name and click **Open**. Authenticate personally in the macOS dialog if prompted.
3. The button appears for about an hour after a blocked attempt. If it is missing, try opening the installed copy once more and check again. If it is still missing, stop. On a managed Mac, contact your administrator.

Keep system protections enabled. TideQuota needs neither Documents access nor Full Disk Access. [Claude’s folder trust prompt](#one-time-claude-code-setup) is separate. See Apple’s [alert guide](https://support.apple.com/en-us/102445) and [button location and timing](https://support.apple.com/guide/mac-help/mh40616/mac).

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

## Choose a widget

- **TideQuota** keeps your existing medium widget. In **Settings → Widgets**, choose and reorder one to three services. The desktop card follows the same order. The time below each service is the reset for the window limiting the orb. **Sync** checks all three services, including hidden ones.
- **TideQuota · Single** shows one service and up to two quota windows with their reset times. Control-click the small widget, choose **Edit Widget**, then select **Codex**, **Claude** or **Antigravity · Gemini**. Add another copy to pin a second service. The refresh arrow checks only the pinned service.

Both sizes refresh without opening a window. Click the orb for details. A timestamp in the header tells you when the data was read. If the visible readings differ in age, **Oldest** identifies the earliest one.

## Refresh and account changes

- New installations default to **Smart**. After you view or refresh quotas, the app checks about every 2 minutes, then every 5 minutes after 10 minutes of inactivity and every 10 minutes after an hour. You can also choose 2, 5 or 10 minutes in **Settings → General**. Repeated failures slow retries for the affected service. Results appear as each service responds.
- Account checks run separately. Codex watches for local sign-in file changes about every 12 seconds. Claude and Antigravity check their sign-in status about every 45 seconds and 105 seconds respectively. After switching, confirm the command-line login and click **Refresh all**.
- A detected account switch clears that service’s reading and history. A temporary error can show a **Cached** reading with its original timestamp only when the account still matches. The orb shows **Stale** when its limiting window resets or the reading reaches 30 minutes, whichever comes first. Other windows may still have usable readings. macOS schedules widget updates, so the widget may lag behind details.
- Close the window to keep syncing. **Quit** stops background checks. Launch at login, the desktop card and account label visibility are optional. Choose English, Chinese or the system language in Settings.

## Trends and alerts

Click the chart in the details window to see the lowest remaining balance at each sample over the last 24 hours. When enough readings show sustained use, the app estimates which window may run out first and when. The estimate appears only if it falls before that window’s reset. A change in usage can move or remove it.

System notifications start off. Enable them individually in **Settings → Alerts & updates** and allow notifications in macOS. A low quota alert fires when the balance crosses down to **5%, 10% or 20%**, as selected. Recovery means the balance went from zero to positive. The first reading establishes a baseline. Cached and incomplete samples do not trigger quota alerts.

## Updating TideQuota

**Did 2.1.0 time out?** Its two-minute limit still applies to this upgrade. [Verify the DMG](#install), quit the app, replace the official copy in the same folder and reopen it. From [2.1.1](Docs/v2.1.1.md) onward, an active update download has up to 10 minutes. A stalled request still times out after 25 seconds.

**Coming from 2.0.x?** Quit the app, [verify the new DMG](#install), replace your existing copy in the same folder and open it once. This is a one-time manual upgrade. Keep the medium widget in place. The agent installer leaves existing copies alone.

Starting with 2.1.0, the app checks GitHub Releases for a newer stable version every 24 hours by default while running. If a check fails, the app may retry after an hour. In **Settings → Alerts & updates**, you can disable daily checks, check manually or enable a separate system notification for new versions. A small **Update** notice may appear on the medium widget. Click it for details.

Downloads start when you choose **Update & restart**. The official app and its parent folder must be writable at `~/Applications/TideQuota.app` or `/Applications/TideQuota.app`. Before swapping apps, TideQuota verifies the DMG’s detached signature, then checks the app and widget identifiers, versions and code signatures. It tries to launch the new copy and restore the old one if launch fails. Custom builds, other locations, read-only installations and releases without the detached signature require a manual update. See the [2.1.0 notes](Docs/v2.1.0.md).

## Privacy

Provider clients may contact their own services. TideQuota shares a local snapshot with its widget, including percentages, timestamps, masked labels and hashed account identifiers. It does not store access tokens or full email addresses in that snapshot. Hide account labels before screen sharing and avoid attaching raw logs to issues.

Trend summaries stay on this Mac and cover up to 24 hours. They include sampled percentages, times, reset windows and a hashed account identifier. Choose **Settings → General → Clear history** to remove them. Update checks request public release information from GitHub without sending account or quota data.

## Build from source

Tested with Xcode 27.3 on Apple silicon. From the repository root, run the offline checks and build the locally signed app.

```sh
bash Tests/run.sh
bash build.sh
```

The app is at `build/Derived/Build/Products/Release/TideQuota.app`. Copy it to **Applications** and open it once before adding the widget.

[Contributing](CONTRIBUTING.md) · [Report a security issue](SECURITY.md) · [MIT License](LICENSE)
