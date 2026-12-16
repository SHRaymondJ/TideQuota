# Changelog · 更新记录

[English overview](README.md) · [中文首页](README.zh-CN.md)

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
