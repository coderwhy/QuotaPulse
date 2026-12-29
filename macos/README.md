[English overview](../README.md) · [简体中文](../README.zh-CN.md)

# Quota Pulse for macOS

A SwiftPM executable using AppKit and SwiftUI. The bundle identifier and executable keep the original AgentQuotaWidget name so upgrades retain preferences and the login item.

## Development

Run these commands from `macos/` with macOS 13+ and a Swift 5.9+ toolchain.

```sh
swift test
./scripts/build-app.sh
codesign --verify --deep --strict --verbose=2 build/AgentQuotaWidget.app
open build/AgentQuotaWidget.app
```

The script resolves its package relative to itself. An explicit output path is relative to the caller, or absolute. For example, from the repository root run `./macos/scripts/build-app.sh --output macos/build/QuotaPulse.app`. Both builds use ad hoc signing without notarization.

Keep the app at a stable location before enabling **Launch at Login**. Quit before replacing it. Check the bundle you actually run.

```sh
bin=build/AgentQuotaWidget.app/Contents/MacOS/AgentQuotaWidget
"$bin" --login-status
"$bin" --check-sources
```

The first command prints the local bundle path and registration state. The second inspects local sources only. Use the settings toggle or explicitly run `"$bin" --enable-login` to register this bundle. macOS may require approval in System Settings. Never publish diagnostic output or unscreened captures.

## Data and timing

- **Auto Refresh** is on by default. Turn it off at the bottom of Settings to stop background quota checks, including at launch, on wake and when changing agent visibility. No quota CLI or network request runs automatically. Click **Refresh Quotas** in Settings, use the refresh button in the widget or menu bar panel, or press **⌘R** with a window focused. Leave an agent on **Automatic** to include it in manual refreshes. **Manual Only** uses calibration values exclusively.
- The app saves `autoRefreshEnabled` in UserDefaults. Re-enabling checks the existing deadlines before resuming. While off, only a failed manual query shows an amber dot.
- **自动刷新**默认开启。在设置底栏关闭后，启动、唤醒和切换 Agent 显示状态都不会自动调用 CLI 或联网查询额度。需要时点击设置顶栏的「刷新额度」、挂件或菜单栏弹窗的刷新按钮，也可在窗口获得焦点时按 **⌘R**。要让某个 Agent 参与手动刷新，请保留「自动读取」，「仅手动校准」只使用填写的数值。倒计时继续运行，只有手动查询失败才提示。重新开启会沿用原有冷却和退避时间。
- [Registry](Sources/QuotaCore/Registry.swift) selects one snapshot at a time. Codex may inspect recent session file tails for quota events. [Orca history](Sources/QuotaCore/OrcaHistory.swift) reads version 1 of `~/Library/Application Support/Orca/orca-usage-readings.json` and rejects ambiguous recent accounts. Antigravity accepts only a single local `default` slot. That label cannot verify the signed-in user. No account identifiers are stored.
- On automatic checks a valid local snapshot younger than 20 minutes suppresses CLI access. History is sampled per window and may lag or remain unchanged. Check the point timestamp, not the file modification time. The widget never writes Orca data.
- [Polling](Sources/QuotaCore/Polling.swift) schedules the next check 20–21 minutes after completion. One in-flight request per agent, a 60-second manual cooldown, and retry delays of 20/40/80 minutes plus 0–60 seconds of jitter limit additional calls. A fallback after CLI failure still counts as a failure. The deadlines survive wake and restart. Manual refresh can bypass fresh local data, never active backoff.
- Countdown ticks use only the local clock every 10 seconds. At 45 minutes a known-reset sample becomes stale in automatic mode and an undated one expires. Known-reset samples expire at reset or after 24 hours, whichever comes first.
- Tests use fixtures and simulated times. They do not validate a live subscription, guarantee provider availability or establish an account-safe request rate.

## Code map

[AgentQuotaWidget](Sources/AgentQuotaWidget) owns the desktop panel, status item and settings. [QuotaCore](Sources/QuotaCore) owns quota parsing, scheduling, display rules and preferences. [Tests](Tests/QuotaCoreTests) cover those rules and native text layout.
