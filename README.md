# CodexQuotaLite v2

超轻量级原生 macOS 菜单栏额度显示器，同时监控 **Codex** 与 **Antigravity (Google)** 额度。纯 AppKit 原生界面 + 按需短生命周期后台采集，**闲时 CPU ≈ 0.0%**，内存占用仅 ~18 MB。

An ultra-lightweight native macOS menu bar & floating capsule quota monitor for **Codex** and **Antigravity**, built with pure AppKit and oneshot `launchd` collection (**~0.0% idle CPU**).

## 核心特性

- **极简双文件架构**：1 个 Python 采集脚本（`codex_quota_fetch.py`）+ 1 个纯 AppKit Swift 界面源码（`CodexQuotaMenuBar.swift`），无 Electron、无 SwiftUI 常驻刷新、无多余依赖。
- **双平台额度监控**：
  - **Codex**：只读读取本机 `~/.codex/auth.json` 查询官方用量与订阅状态，外加只读查询 `~/.codex/state_5.sqlite` 汇总近 14/30 天本机 Token 消耗。
  - **Antigravity (Google)**：调用官方 `agy -p "/usage" --output-format json` 读取 Gemini 5h / 周额度与 Claude·GPT 5h / 周额度（不消耗模型 Token）。
- **三种交互视图**：
  - **菜单栏双迷你进度条**：Retina 绘制 `Cdx` + `AGY` 状态条；左键展开卡片面板，右键打开快捷菜单。
  - **桌面磨砂悬浮胶囊**：可拖动并记忆位置，展示核心窗口进度与重置倒计时，支持随时开关。
  - **懒加载卡片 Popover**：打开时按需渲染、关闭即销毁（0% 后台界面消耗），包含「概览」与「设置」标签及 14 天悬停柱状图。
- **低额度桌面提醒**：内置跨刷新去重机制，避免重复弹窗打扰。
- **内核事件驱动**：通过 macOS `kqueue`（`DispatchSourceFileSystemObject`）监听快照文件变更，彻底告别定时轮询。

## 环境要求

- macOS 14+（推荐 Apple Silicon）
- Xcode Command Line Tools（提供 `swiftc`）
- Python 3（macOS 自带 `/usr/bin/python3` 即可）
- 本机已登录 Codex（`~/.codex/auth.json`）；如需监控 Antigravity 额度，需已安装并登录 `agy` CLI

## 快速安装

```bash
git clone https://github.com/phlyals/CodexQuotaLite.git
cd CodexQuotaLite
chmod +x install.sh uninstall.sh
./install.sh
```

脚本会自动完成：
1. 将 `codex_quota_fetch.py` 安装到 `~/.local/bin/codex-quota-fetch`
2. 使用 `swiftc -O` 编译 `CodexQuotaMenuBar.swift` 到 `~/.local/bin/codex-quota-menubar`
3. 写入并加载两个 `launchd` 任务（每 5 分钟采集一次 + 登录自动启动菜单栏 UI）

> 若你已有自定义的 LaunchAgent 前缀，可通过环境变量覆盖：`CODEX_QUOTA_LABEL_PREFIX=com.yourname.codexquota ./install.sh`

## 常用维护命令

```bash
# 手动触发一次采集
~/.local/bin/codex-quota-fetch --once

# 修改 Swift 源码后重新编译并热重启菜单栏进程
swiftc -O -framework AppKit -framework Foundation CodexQuotaMenuBar.swift -o ~/.local/bin/codex-quota-menubar.new \
  && mv -f ~/.local/bin/codex-quota-menubar.new ~/.local/bin/codex-quota-menubar \
  && launchctl kickstart -k "gui/$(id -u)/com.codexquotalite.menubar"

# 卸载（加 --purge 可连同本地缓存一并删除）
./uninstall.sh
```

## 隐私与数据边界

- 所有凭据与用量快照仅在本机处理，快照保存在 `~/Library/Application Support/CodexQuotaLite/quota.json`。
- 不包含任何遥测、统计上报或第三方中转服务器。

## License

MIT
