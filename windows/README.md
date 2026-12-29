[English overview](../README.md) · [中文概览](../README.zh-CN.md)

# Quota Pulse for Windows

## Download · 下载

Sign in to GitHub, open a successful [Windows run on main](https://github.com/coderwhy/QuotaPulse/actions/workflows/windows.yml?query=branch%3Amain) and select **QuotaPulse-Windows** under Artifacts. Extract the archive first.

| File | Use |
| --- | --- |
| `QuotaPulse-Setup-x64.exe` | NSIS installer for the current user · 当前用户安装包 |
| `QuotaPulse-Portable-x64.zip` | Extract and run `QuotaPulse.exe` · 解压后直接运行 |

Windows x64 requires the Microsoft Edge WebView2 Runtime. The executables are unsigned. CI artifacts expire according to repository retention settings. Keep the executable at a stable path when using Launch at Login. Disable the switch before moving a portable copy.

## Controls · 操作

- Left-click the tray waveform to open or dismiss the panel. Click outside or press Esc to close it. Right-click for visibility, pinning, settings and quit. Hover for a summary.
- Drag the desktop card to move it. Double-click an agent or click an empty row to calibrate it. Hover over a day for reset details. Ctrl+R refreshes, Ctrl+, opens settings and Ctrl+Q quits while a window has focus.
- 设置里可切换语言、调整 Agent 顺序、校准缺失窗口，分别保存两种玻璃预设。开机自启动读写当前用户的 Run 注册表项并回读校验。Windows 11 支持时使用 DWM 临时窗口背景，其他环境保留透明圆角和自绘玻璃层。
- **Auto Refresh** is on by default. Turn it off at the bottom of Settings to stop background quota checks, including at launch, on wake and when changing agent visibility. No quota CLI or network request runs automatically. Click **Refresh Quotas** in Settings, use the refresh button in the widget or tray panel, or press **Ctrl+R** with a window focused. Leave an agent on **Automatic** to include it in manual refreshes. **Manual Only** uses calibration values exclusively.
- **自动刷新**默认开启。在设置底栏关闭后，启动、唤醒和切换 Agent 显示状态都不会自动调用 CLI 或联网查询额度。需要时点击设置顶栏的「刷新额度」、挂件或托盘弹窗的刷新按钮，也可在窗口获得焦点时按 **Ctrl+R**。要让某个 Agent 参与手动刷新，请保留「自动读取」，「仅手动校准」只使用填写的数值。

## Data and privacy · 数据与隐私

The [seven sources](../README.md#where-readings-come-from) match the Mac version. The Rust engine reads up to 16 recent Codex session tails (1 MiB each) in `%USERPROFILE%\.codex\sessions`. It looks for `Orca\orca-usage-readings.json` under both `%APPDATA%` and `%LOCALAPPDATA%`. Recent conflicting accounts are rejected. Antigravity requires a single local default slot, which cannot prove the current identity.

The Rust engine saves `autoRefreshEnabled` in `preferences.json` in the app’s local data directory. Turning it back on respects existing cooldowns and retry delays. While off, countdowns continue and the amber dot only signals a failed manual query.

Automatic reads prefer valid local snapshots under 20 minutes old. When eligible, the app runs fixed Codex RPC, `agy usage --json` or GitHub CLI quota commands without a console. The four other providers require Orca history or manual input. CLI discovery is limited to common install directories, including npm, WinGet links, Scoop shims and local programs. Custom paths may be missed.

每个 Agent 独立调度，自动间隔为 20 分钟加 0–60 秒随机延迟。手动刷新至少间隔 60 秒，失败后按 20、40、80 分钟加随机延迟退避。冷却和退避跨重启保留。每 10 秒按本地时钟更新倒计时，关闭自动刷新后只提示手动查询失败。开启时采样满 45 分钟提示陈旧，未知重置时间的读数届时失效。已知重置时间的读数到点或满 24 小时失效。CLI 可能联网，无法保证服务商不会限流。应用保存偏好、手动校准、窗口坐标和调度状态，不直接读取认证文件或持久化命令输出、聊天内容与账号标识。

## Build · 构建

Use Node.js 22.12+, Rust stable MSVC, Visual Studio C++ Build Tools with a Windows SDK, and WebView2. From `windows/` run

```powershell
npm ci
npm run check
npm test
npm run build
cargo test --locked --manifest-path src-tauri/Cargo.toml
npm run tauri -- build --bundles nsis
```

The executable is in `src-tauri/target/release/` and the installer in `bundle/nsis/` beneath it. Run `npm run tauri -- dev` for the desktop app. Browser-only `npm run dev` uses fixed sample data for visual checks at `/?view=widget&lang=zh`, `/?view=popup&white&lang=en` and `/?view=settings&lang=en`. It does not touch Windows settings or real quotas.
