# 潮汐额度 · TideQuota

**从触控板右边缘双指向左一划，就能在 Mac 通知中心看到 Codex、Claude 和 Antigravity 还剩多少额度。**

[English](README.md) · [中英双语使用手册（PDF）](Docs/TideQuota-Guide.pdf) · [更新记录](CHANGELOG.md)

[下载 macOS 安装包](https://github.com/SHRaymondJ/TideQuota/releases/download/v2.0.0/TideQuota-2.0.0-macOS.dmg) · [所有版本](https://github.com/SHRaymondJ/TideQuota/releases)

**让 AI 助手帮你安装** · [给 Agent 的安装说明](AGENTS.md) · [查看安装脚本](install.sh)

把下面这句话发给能在你 Mac 上执行命令的助手就行。

> 帮我在这台 Mac 上安装并打开潮汐额度，按 https://github.com/SHRaymondJ/TideQuota 仓库里的 AGENTS.md 操作。

需要 macOS 26 或更高版本。助手会校验安装包，保留已有的应用。遇到系统安全提示，由你决定是否允许。最后在[通知中心添加小组件](#安装到通知中心)。

<p align="center">
  <img src="Docs/zh/Widget.png" width="344" alt="潮汐额度通知中心小组件，含三个水球和刷新按钮">
</p>

点右上角的**刷新**就能原地更新。点水球可以打开详情，查看登录账号、每个周期的剩余额度和重置时间。菜单栏不用再挤一个图标。

水球显示的是**各周期中剩余比例最低的一项**。假如 5 小时额度还剩 80%，本周却只剩 12%，水球就显示 **12%**。

<p align="center">
  <img src="Docs/zh/Example.png" width="660" alt="详情窗口展示脱敏账号、各周期额度和单独刷新按钮">
  <br><sub>图中为示例数据</sub>
</p>

## 安装到通知中心

需要 **macOS 26 或更高版本**。通用安装包包含 Apple 芯片和 Intel 两种架构，目前只在 Apple 芯片 Mac 上做过实机测试。

1. 打开 `TideQuota-2.0.0-macOS.dmg`，把**潮汐额度**拖入“应用程序”，再从“应用程序”里打开一次。
2. 在下表列出的本机客户端登录。只用一家服务，装好那一家的客户端就行。
3. 点菜单栏右上角的日期和时间，在通知中心底部点**编辑小组件**。搜索“潮汐额度”或“TideQuota”，点 **+**，再点**完成**。

本版采用本机临时签名，未经 Apple 公证。macOS 可能拦截应用或小组件。若无法确认安装包来源，可以按下方步骤从源码构建。请保留系统安全保护。

## 额度从哪里来

| 服务 | 在哪里登录 | 读取内容 |
| --- | --- | --- |
| Codex | 在 Codex CLI 或带有兼容 CLI 的客户端中登录 ChatGPT 账号 | 通过本机 Codex 服务读取账号和额度 |
| Claude | 在 Claude Code 命令行中登录 Claude 订阅账号 | 在安全模式下检查登录状态并读取 `/usage` |
| Antigravity | 在 Antigravity 命令行工具 `agy` 中登录 Google 账号 | 检查登录状态，读取 `agy usage --json` 中的 Gemini 额度 |

潮汐额度跟随**本机命令行工具登录的账号**。浏览器、编辑器和 T3 会话里选中的账号可能不同。此版本不显示 API 密钥对应的账单余额。若某项没有数据，先确认对应客户端已经安装并登录。客户端输出格式变化或身份核对失败也会影响读取。

### 首次设置 Claude Code

潮汐额度会在启动或首次查询 Claude 时创建专用文件夹 `~/Library/Application Support/TideQuota/Claude`。每次读取用量，都在这个文件夹里用 `--safe-mode` 启动 Claude Code 并执行 `/usage`。潮汐额度不访问最近打开的项目，也不读取 Claude 会话文件。无需授予“文稿”访问权限或“完全磁盘访问权限”。

如果 Claude Code 提示你确认是否信任文件夹，按以下步骤设置一次即可。

1. 在主面板的 **Claude** 一行点**复制设置命令**，粘贴到“终端”并运行。也可以直接运行下面这条命令。

   ```sh
   cd "$HOME/Library/Application Support/TideQuota/Claude" && claude --safe-mode
   ```

2. 核对路径并检查文件夹内容，再自行决定是否**只信任这个专用文件夹**。潮汐额度不会替你确认。
3. 退出 Claude Code，回到主面板刷新 Claude。拒绝信任可能导致 Claude 额度暂时无法读取，不影响 Codex 和 Antigravity。

## 刷新与切换账号

- 后台默认每 **5 分钟**查询一次，可在偏好设置里选 **2、5、10 分钟**。三家同时查询，谁先返回就先显示谁。
- 账号检查另有频率。Codex 约每 12 秒检查一次本机登录文件有没有变化。Claude 约每 45 秒、Antigravity 约每 105 秒检查一次登录状态。刚切号时，先确认命令行也切到了新账号，再点**全部刷新**。
- 发现账号变化时，应用会清空对应的旧读数并重新查询。决定水球读数的周期一到重置时间，或读数满 30 分钟，就会过期。macOS 负责调度小组件更新，所以通知中心的数字可能比详情窗口晚一些。
- 关闭详情窗口后仍会后台同步。点**退出应用**才会暂停。偏好设置里可选择登录 Mac 时启动、额外显示桌面卡片、隐藏账号标识，以及使用中文、英文或跟随系统语言。

## 隐私

各客户端在查询时可能会访问自家服务。应用通过本机缓存向小组件提供额度、时间、脱敏账号标识和账号摘要。缓存不保存登录令牌或完整邮箱。共享屏幕前可隐藏账号标识，反馈问题时请勿上传原始日志。

## 从源码构建

已在 Apple 芯片 Mac 上使用 Xcode 27.3 测试。在项目根目录依次运行离线测试和构建命令。

```sh
bash Tests/run.sh
bash build.sh
```

构建产物位于 `build/Derived/Build/Products/Release/TideQuota.app`。将它复制到“应用程序”并打开一次，再按上面的步骤添加小组件。

[参与开发](CONTRIBUTING.md) · [报告安全问题](SECURITY.md) · [MIT 许可证](LICENSE)
