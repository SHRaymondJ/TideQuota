# Changelog · 更新记录

[English overview](README.md) · [中文首页](README.zh-CN.md)

## v2.1.4

[Release notes · 版本说明](Docs/v2.1.4.md)

- Fixed a widget that could keep showing old readings after an in-app update. Outdated readings now say **Stale**. Account sign-in has a separate message.
- 修复应用内升级后小组件可能一直停在旧读数的问题。读数失效时显示「待更新」，需要重新登录时仍显示「请登录」。

## v2.1.3

[Release notes · 版本说明](Docs/v2.1.3.md)

- Recover faster after brief outages with short retries (24 seconds, then 2 minutes) before backing off. Separate transient network drops and unverified identity probes from sign-outs, keep cached readings only when the account identity matches, preserve prior 24-hour trends across inconclusive checks, and show a copyable `claude auth login --claudeai` action when Claude Code sign-in expires.
- 短暂断网或账号核验未果后，会按 24 秒、2 分钟的节奏更快自动重试，再进入常规退避。区分网络波动与退出登录：未确认身份时绝不沿用旧额度也不清空既有 24 小时趋势，仅在确认同一账号时保留带时间的缓存；Claude Code 登录过期时直接提示，并提供一键复制登录命令。

## v2.1.2

[Release notes · 版本说明](Docs/v2.1.2.md)

- See the time left until reset under each orb. Single-service widgets show each limit separately. English timers use shorter labels and larger digits. These countdowns add no quota requests.
- 水球下方显示距离重置还有多久，单服务组件分行显示各周期的倒计时。英文版精简文字、放大数字。倒计时不增加额度查询。

## v2.1.1

[Release notes · 版本说明](Docs/v2.1.1.md)

- Active DMG downloads now have up to 10 minutes instead of 2. The 25-second inactivity timeout is unchanged. If 2.1.0 times out while getting this update, install the DMG manually.
- 更新包下载时限从 2 分钟延长到 10 分钟，连续 25 秒收不到数据仍会超时。若 2.1.0 下载本次更新超时，请手动安装 DMG。

## v2.1.0

[Release notes · 版本说明](Docs/v2.1.0.md)

### English

- Pin one service per small widget. Choose and reorder up to three on the existing medium widget. Both sizes refresh in place.
- Smart refresh adapts to activity and failures. Orbs distinguish **&lt;1%** and **&gt;99%** from empty and full, identify the limiting window and label temporary cached readings.
- Review local 24-hour trends and estimates of when a window may run out. Low quota, recovery and release notifications are opt-in.
- Daily GitHub Releases checks can be disabled. Choose when to download and restart. Users on 2.0.x need one manual upgrade to get this feature.

### 中文

- 新增可固定一家服务的小号组件。已有中号组件可保留，支持选择一至三家并调整顺序。两种尺寸都能原地刷新。
- 智能刷新会根据使用频率和查询失败情况调整间隔。水球区分 **&lt;1%**、**&gt;99%** 与真正用完、回满，标出限制周期和临时缓存。
- 在本机查看最近 24 小时的趋势和预计耗尽时间。低额度、恢复和新版系统通知都需自行开启。
- 默认每天检查 GitHub Releases，可以关闭。用户点更新后才会下载和重启。2.0.x 用户需先手动升级一次。

## v2.0.1

- The English and Chinese guides now explain how to verify the download, handle the first macOS alert and recognize warnings that require stopping. Agents leave security decisions to the user. The updated PDF is included in the disk image. If you already use 2.0.0, you can [read the guide](Docs/TideQuota-Guide.pdf) without reinstalling.
- 中英文安装说明、双语手册和 Agent 指南补充了下载校验、首次打开和必须停止安装的情况。系统安全提示由用户本人确认。安装包内含新版 PDF。已安装 2.0.0 的用户可[直接看手册](Docs/TideQuota-Guide.pdf)，无需重装。

## v2.0.0

### English

- **Notification Center** — Sync directly from the widget. Click an orb for detailed usage windows, reset times and individual provider refresh controls.
- **Faster feedback** — Codex, Claude and Antigravity refresh in parallel. Each reading appears as soon as its provider responds.
- **Privacy** — Claude Code runs in its own directory. TideQuota never selects a recent project or approves a trust dialog. Missing clients and incomplete setup are marked separately.
- **Account changes** — TideQuota checks local client identities, discards mismatched readings and shows masked account labels. You can hide the labels entirely.
- **Preferences** — Choose a 2, 5 or 10 minute refresh interval, launch at login, an extra desktop card, and English, Chinese or automatic language selection.
- **Distribution** — Universal DMG for macOS 26 and later, a bilingual guide and offline provider tests. The build is ad hoc signed, without Apple notarization. Intel hardware remains untested.

### 中文

- **通知中心**　点刷新可原地更新，点水球查看各周期用量和重置时间。详情页支持单独刷新一家服务。
- **读取速度**　三家服务并行查询，先返回的读数先显示。
- **目录隔离**　Claude Code 只在专用文件夹中查询。不会选择最近打开的项目或自动确认信任。主窗口区分未找到客户端和需要完成设置。
- **切换账号**　核对本机客户端的登录身份，放弃与当前账号不符的读数。账号标识默认脱敏，也可以完全隐藏。
- **偏好设置**　支持 2、5、10 分钟刷新间隔、登录时启动、额外的桌面卡片，以及中文、英文和跟随系统三种语言设置。
- **安装与测试**　提供适用于 macOS 26 及以上版本的通用 DMG、双语使用手册和离线测试。应用使用本机临时签名，未经 Apple 公证，Intel 机型尚未实测。
