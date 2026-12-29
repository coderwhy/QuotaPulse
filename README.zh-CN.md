[English](README.md) | 简体中文

# Quota Pulse

**Indigo Aurora Liquid Glass** · 在桌面、macOS 菜单栏或 Windows 系统托盘查看编程 Agent 的剩余额度与重置时间。

<p align="center">
  <img src="docs/assets/showcase-zh.png" width="326" alt="四个 Agent 的示例额度，以及 12 月 28 日至 1 月 4 日的跨年重置日程">
  <img src="docs/assets/settings-zh.png" width="514" alt="选择 Agent、校准额度、切换语言与微调玻璃外观">
</p>

[![macOS](https://github.com/coderwhy/QuotaPulse/actions/workflows/macos.yml/badge.svg)](https://github.com/coderwhy/QuotaPulse/actions/workflows/macos.yml) · [本地构建](#本地构建) · [![Windows](https://github.com/coderwhy/QuotaPulse/actions/workflows/windows.yml/badge.svg)](https://github.com/coderwhy/QuotaPulse/actions/workflows/windows.yml) · [Windows 下载与构建](windows/README.md) · [MIT](LICENSE)

## 还剩多少额度，什么时候恢复？

- **同屏看余量。** 支持七种 Agent。隐藏桌面挂件后，点击菜单栏的波形图标，仍能随时查看额度。
- **提前安排八天的工作。** 重置日程（Reset Horizon）覆盖今天和接下来七天，支持跨月和跨年。倒计时每 10 秒按本地时钟更新。
- **查清读数来源。** 双击 Agent 查看来源和采样时间。缺少某个窗口时可以单独校准，保留其他窗口的自动读数。
- **调整桌面观感。** 在液态清透和深邃烟熏之间切换，独立调整透明度和反光强度。中英文即时切换，支持开机自启动。

## 数据从哪里来

自动模式先检查本地数据。下表中的 Orca 记录指 Orca 写入本机的用量历史。仅安装客户端并不保证能读到额度。

| Agent | 来源和覆盖范围 |
| --- | --- |
| Codex | 优先读取近期本地会话中的额度事件或 Orca 记录，必要时通过 `codex app-server` 请求 `account/rateLimits/read`。按实际返回显示 5 小时和 7 天窗口。 |
| Antigravity | 优先读取 Orca 本机默认账号槽位的记录，必要时调用 `agy usage --json`，显示 Gemini 的 5 小时和每周额度。 |
| Claude Code | 仅读取 Orca 记录中的会话与每周额度。 |
| Cursor | 仅读取 Orca 记录中的账期总额或 Cursor Models、Other Models 分组。 |
| GitHub Copilot | 优先读取 Orca 记录，必要时通过已登录的 `gh api /copilot_internal/user` 读取有限额的高级请求、聊天和补全额度。该内部接口可能变化。 |
| Gemini CLI | 仅读取 Orca 记录，显示有效模型中最低的剩余比例。 |
| OpenCode | 仅读取 Orca 记录中的 OpenCode Go 会话、每周和每月额度。 |

切到「仅手动校准」可停止该 Agent 的自动读取。缺失或过期的读数不会自动补成满额。

## 查询频率与隐私

- **自动刷新**默认开启。在设置底栏关闭后，启动、唤醒和切换 Agent 显示状态都不会自动调用 CLI 或联网查询额度。需要时点击设置顶栏的「刷新额度」、挂件或菜单栏／托盘弹窗的刷新按钮，也可在窗口获得焦点时按 **⌘R**（Mac）或 **Ctrl+R**（Windows）。要让某个 Agent 参与手动刷新，请保留「自动读取」，「仅手动校准」只使用填写的数值。
- 每个 Agent 独立调度。自动检查完成后等待 **20–21 分钟**，其中包含 0–60 秒随机延迟。有效本地快照不足 20 分钟时跳过 CLI。Orca 主要在额度变化时记点，打开 Orca 仍可能产生额外请求。
- 同一 Agent 同时最多查询一次。手动刷新间隔至少 **60 秒**，可跳过新鲜缓存。命令失败、超时或被限流后，依次等待 **20、40、80 分钟**，另加随机延迟。手动刷新也遵守退避，唤醒和重启不会清除等待时间。
- 倒计时每 10 秒在本地更新。关闭自动刷新时，琥珀点只提示手动查询失败。开启时，采样满 45 分钟也会提示陈旧。没有重置时间的读数届时失效。已知重置时间的读数到点失效，最长保留 24 小时。
- **无需提供凭据。** 组件不直接读取钥匙串或认证文件。已有 CLI 使用自身登录态，可能向服务商联网查询。本机只保存偏好、手动校准值和调度状态，不保存命令回复或对话文本。
- 默认槽位不能证明当前登录身份。切换账号后请核对读数来源和采样时间。[本地数据与限制](macos/README.md)

## 本地构建

需要 macOS 13 或更高版本，以及包含 Swift 5.9 以上工具链的 Xcode 15 或更高版本。

```sh
git clone https://github.com/coderwhy/QuotaPulse.git
cd QuotaPulse/macos
swift test
./scripts/build-app.sh
open build/AgentQuotaWidget.app
```

构建脚本执行 ad hoc 签名和严格校验，产物未经 Apple 公证。[GitHub Actions](https://github.com/coderwhy/QuotaPulse/actions/workflows/macos.yml) 在 macOS 15 上运行测试，上传与构建机架构一致的 `QuotaPulse-macOS.zip`。

## Windows

进入成功的 [Windows 构建记录](https://github.com/coderwhy/QuotaPulse/actions/workflows/windows.yml)，下载 **QuotaPulse-Windows**。可选择 x64 NSIS 安装程序或便携 ZIP，两者均依赖 WebView2，尚未做代码签名。左键点击托盘波形看额度，右键切换桌面模式，双击 Agent 进入校准。

[Windows 版](windows/README.md) 使用 Tauri 2、Rust 和 TypeScript，优先读取本地 Codex 会话以及漫游和本地应用数据目录下的 Orca 记录。装好构建工具后，在 `windows/` 依次运行 `npm ci` 和 `npm run tauri -- build`。

## 许可证

[MIT 许可证](LICENSE) · Copyright (c) 2026 coderwhy
