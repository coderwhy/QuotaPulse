English | [简体中文](README.zh-CN.md)

# Quota Pulse

**Indigo Aurora Liquid Glass** · A desktop widget for coding agent quotas, with quick access from the macOS menu bar or Windows system tray.

<p align="center">
  <img src="docs/assets/showcase-en.png" width="326" alt="Four sample agents with remaining quotas and resets from December 28 to January 4">
  <img src="docs/assets/settings-en.png" width="514" alt="Agent selection, manual fallback, language and glass controls">
</p>

[![macOS](https://github.com/coderwhy/QuotaPulse/actions/workflows/macos.yml/badge.svg)](https://github.com/coderwhy/QuotaPulse/actions/workflows/macos.yml) · [Build for Mac](#build-for-mac) · [![Windows](https://github.com/coderwhy/QuotaPulse/actions/workflows/windows.yml/badge.svg)](https://github.com/coderwhy/QuotaPulse/actions/workflows/windows.yml) · [Windows downloads and build](windows/README.md) · [MIT](LICENSE)

## When can I use my agent again?

- **See what is left.** Compare quota windows across seven agents. Click the menu bar waveform for a quick look, even with the desktop widget hidden.
- **Plan the next eight days.** Reset Horizon shows today and the next seven days, including dates across month and year boundaries. The countdown ticks locally every 10 seconds.
- **Check the source.** Double-click an agent to inspect its source and sample time. Fill a missing window manually without overriding a valid automatic reading.
- **Make it yours.** Choose Liquid Clear or Smoked Glass, adjust transparency and specular highlights, switch between English and Simplified Chinese instantly, and optionally launch at login.

## Where readings come from

Automatic mode checks local data first. Orca history means the local usage history written by Orca. Installing an agent alone does not guarantee a reading.

| Agent | Sources and coverage |
| --- | --- |
| Codex | Recent local session quota events or Orca history, then `codex app-server` → `account/rateLimits/read`. Shows 5h and 7d when reported. |
| Antigravity | Orca history for the local default slot, then `agy usage --json` for Gemini 5h and weekly buckets. |
| Claude Code | Orca history only · session and weekly. |
| Cursor | Orca history only · plan/monthly or Cursor Models and Other Models. |
| GitHub Copilot | Orca history, then signed-in `gh api /copilot_internal/user` for finite premium, chat and completion quotas. This internal endpoint may change. |
| Gemini CLI | Orca history only · lowest remaining percentage among valid model buckets. |
| OpenCode | Orca history only · OpenCode Go session, weekly and monthly windows. |

Use **Manual Only** to stop automatic reads for an agent. An absent or expired reading never implies a full quota.

## Refresh and privacy

- **Auto Refresh** is on by default. Turn it off at the bottom of Settings to stop background quota checks, including at launch, on wake and when changing agent visibility. No quota CLI or network request runs automatically. Click **Refresh Quotas** in Settings, use the refresh button in the widget or menu bar/tray panel, or press **⌘R** (Mac) or **Ctrl+R** (Windows) with a window focused. Leave an agent on **Automatic** to include it in manual refreshes. **Manual Only** uses calibration values exclusively.
- Each agent has its own timer. Automatic checks are scheduled **20–21 minutes** after completion, including 0–60 seconds of jitter. A valid local snapshot less than 20 minutes old skips the CLI. History records changes, so an open Orca window alone cannot guarantee zero additional requests.
- One check per agent can run at a time. Manual refresh can bypass a fresh sample after **60 seconds**. Failed commands, including timeouts and rate limits, delay retries by **20, 40, then 80 minutes** plus jitter, even for manual refresh. Sleep and restart do not clear these deadlines.
- Countdowns update locally every 10 seconds. With Auto Refresh off, the amber dot only signals a failed manual check. With it on, a sample is also marked stale at 45 minutes. Without a reset time it expires then. A known reset expires at the earlier of reset or 24 hours after sampling.
- **No credentials to enter.** Quota Pulse never reads keychain entries or sign-in files directly. Existing CLIs use their own sessions and may contact their providers. The app stores preferences, manual values and scheduling state locally. It does not save CLI replies or chat text.
- A default slot is not proof of identity. Check source and time after switching accounts. [More on local data and limitations](macos/README.md).

## Build for Mac

Requires macOS 13 or later and Xcode 15 or later with Swift 5.9+.

```sh
git clone https://github.com/coderwhy/QuotaPulse.git
cd QuotaPulse/macos
swift test
./scripts/build-app.sh
open build/AgentQuotaWidget.app
```

The build is ad hoc signed and verified, without Apple notarization. [GitHub Actions](https://github.com/coderwhy/QuotaPulse/actions/workflows/macos.yml) runs tests on macOS 15 and uploads `QuotaPulse-macOS.zip` for the runner architecture.

## Windows

Open a successful [Windows workflow run](https://github.com/coderwhy/QuotaPulse/actions/workflows/windows.yml) and download **QuotaPulse-Windows**. Choose the x64 NSIS installer or the portable ZIP. Both use WebView2 and are unsigned. Left-click the waveform to check quota, right-click to change the desktop mode, or double-click an agent to calibrate it.

The [Windows app](windows/README.md) uses Tauri 2, Rust and TypeScript. It checks local Codex sessions and Orca history in the roaming and local application data directories before eligible CLI calls. To build on Windows with the prerequisites installed, run `npm ci` and `npm run tauri -- build` in `windows/`.

## License

[MIT License](LICENSE) · Copyright (c) 2026 coderwhy
