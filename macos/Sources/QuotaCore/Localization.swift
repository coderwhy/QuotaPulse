import Foundation

public enum LanguagePreference: String, CaseIterable, Sendable {
    case system
    case zhHans = "zh-Hans"
    case english = "en"

    public func resolve(_ preferredLanguages: [String] = Locale.preferredLanguages) -> UILanguage {
        switch self {
        case .system:
            return preferredLanguages.first?.lowercased().hasPrefix("zh") == true ? .chinese : .english
        case .zhHans: return .chinese
        case .english: return .english
        }
    }
}

extension Preferences {
    public var language: LanguagePreference {
        get { LanguagePreference(rawValue: defaults.string(forKey: "language") ?? "") ?? .system }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "language") }
    }
}

// Preserve the original Period.rawValue keys in saved calibrations. Only presentation is localized.
public enum UILanguage: CaseIterable, Sendable {
    case chinese, english
    public var locale: Locale { Locale(identifier: pair("zh_CN", "en_US")) }

    public enum Key: CaseIterable {
        case language, system, chinese, english, preview, left, low, timeline, today, noResets, noEvents
        case enable, quota, refresh, loading, settings, pin, unpin, desktop, floating, hide, show, agents
        case glass, previewFour, endPreview, quit, title, moveUp, moveDown, detected, autoRefresh, autoRefreshHint, done
        case tune, transparency, specular, restore, restoreHint, autoShow, resetShow, automatic, manualOnly
        case current, sampled, fallback, manual, fallbackHint, manualHint, unset, resetTime, remaining
        case desktopWidget, login, loginError, approval, calibrate, stale, failed
        case missing, expired, mixed, detectionHint, visibilityHint
    }

    private func pair(_ zh: String, _ en: String) -> String { self == .chinese ? zh : en }

    public subscript(_ key: Key) -> String {
        switch key {
        case .language: return pair("语言", "Language")
        case .system: return pair("跟随系统", "Follow System")
        case .chinese: return pair("简体中文", "Simplified Chinese")
        case .english: return pair("英语", "English")
        case .preview: return pair("示例", "Preview")
        case .left: return pair("剩余 / 重置倒计时", "Left / Resets in")
        case .low: return pair("额度偏低", "Low quota")
        case .timeline: return pair("重置日程", "Reset Horizon")
        case .today: return pair("今天", "Today")
        case .noResets: return pair("暂无即将重置的窗口", "No upcoming resets")
        case .noEvents: return pair("当天无重置", "No resets on this day")
        case .enable: return pair("在设置中启用 Agent", "Enable an agent in Settings")
        case .quota: return pair("剩余额度", "Remaining quota")
        case .refresh: return pair("刷新额度", "Refresh Quotas")
        case .loading: return pair("读取中", "Loading")
        case .settings: return pair("设置", "Settings")
        case .pin: return pair("置顶", "Keep on Top")
        case .unpin: return pair("取消置顶", "Unpin")
        case .desktop: return pair("贴合桌面", "Pin Widget to Desktop")
        case .floating: return pair("置顶悬浮", "Keep Widget on Top")
        case .hide: return pair("隐藏桌面挂件", "Hide Desktop Widget")
        case .show: return pair("显示桌面挂件", "Show Desktop Widget")
        case .agents: return pair("显示 Agent", "Show Agents")
        case .glass: return pair("玻璃外观", "Glass Style")
        case .previewFour: return pair("预览四个 Agent", "Preview 4 Agents")
        case .endPreview: return pair("结束预览", "End Preview")
        case .quit: return pair("退出 Quota Pulse", "Quit Quota Pulse")
        case .title: return pair("Agent 管理与数据源校准", "Agents & Calibration")
        case .moveUp: return pair("上移", "Move Up")
        case .moveDown: return pair("下移", "Move Down")
        case .detected: return pair("已检测到", "Detected")
        case .detectionHint:
            return pair("彩点表示已检测到安装或有效读数", "A dot indicates an installation or a valid reading")
        case .visibilityHint:
            return pair("自动显示已检测到或有校准值的 Agent", "Show this agent automatically when detected or calibrated")
        case .autoRefresh: return pair("自动刷新", "Auto Refresh")
        case .autoRefreshHint:
            return pair("关闭后仅在点击刷新时查询额度，后台不自动请求。", "When off, quotas update only when you click Refresh.")
        case .done: return pair("完成", "Done")
        case .tune: return pair("玻璃外观微调", "Glass Appearance")
        case .transparency: return pair("透明度", "Transparency")
        case .specular: return pair("反光强度", "Specular")
        case .restore: return pair("恢复推荐值", "Reset Defaults")
        case .restoreHint:
            return pair("恢复当前外观的透明度和反光强度", "Reset transparency and specular highlights for this style")
        case .autoShow: return pair("自动显示", "Auto")
        case .resetShow: return pair("恢复自动显示", "Reset to Auto")
        case .automatic: return pair("自动读取", "Automatic")
        case .manualOnly: return pair("仅手动校准", "Manual Only")
        case .current: return pair("当前读数", "Current Quota")
        case .sampled: return pair("数据来源  /  采样时间", "Source  /  Sample Time")
        case .fallback: return pair("备用校准", "Manual Fallback")
        case .manual: return pair("手动校准", "Manual Calibration")
        case .fallbackHint:
            return pair(
                "勾选要补充的窗口，仅在自动读数缺失或过期时使用。", "Selected values apply only when readings are missing or expired."
            )
        case .manualHint:
            return pair(
                "勾选窗口，设置剩余比例与下次重置时间。", "Select a window, then set the remaining quota and next reset.")
        case .unset: return pair("未设置重置时间", "No reset time set")
        case .resetTime: return pair("下次重置时间", "Next reset")
        case .remaining: return pair("剩余比例", "Quota remaining")
        case .desktopWidget: return pair("桌面挂件", "Desktop Widget")
        case .login: return pair("开机自启动", "Launch at Login")
        case .loginError:
            return pair(
                "无法更改登录项，请检查系统设置中的登录项。",
                "Couldn’t change the login item. Check Login Items in System Settings.")
        case .approval:
            return pair("请在系统设置的登录项中允许 Quota Pulse。", "Allow Quota Pulse in Login Items in System Settings.")
        case .calibrate: return pair("暂无数据 · 点击校准", "No data · Click to calibrate")
        case .stale: return pair("数据已陈旧", "Data may be stale")
        case .failed: return pair("刷新失败", "Refresh failed")
        case .missing: return pair("暂无数据", "No data")
        case .expired: return pair("校准已过期", "Calibration expired")
        case .mixed: return pair("含手动校准", "Partly manual")
        }
    }

    public func option(_ choice: LanguagePreference, compact: Bool = false) -> String {
        switch choice {
        case .system: return compact ? pair("跟随系统", "System") : self[.system]
        case .zhHans: return compact ? "中文" : self[.chinese]
        case .english: return compact ? "English" : self[.english]
        }
    }
    public func count(_ n: Int) -> String { pair("\(n) 个 Agent", "\(n) " + (n == 1 ? "Agent" : "Agents")) }
    public func show(_ service: Service) -> String { pair("显示 ", "Show ") + service.rawValue }
    public func style(_ value: LiquidGlassStyle) -> String {
        switch value {
        case .clear: return pair("液态清透", "Liquid Clear")
        case .smoked: return pair("深邃烟熏", "Smoked Glass")
        }
    }
    public func period(_ value: Period, for service: Service) -> String {
        switch value {
        case .short, .week, .credits: return value.rawValue
        case .month: return service == .cursor ? pair("账期", "Plan") : pair("月度", "Monthly")
        case .models: return pair("自研", "Cursor")
        case .other: return pair("其他", "Other")
        case .chat: return pair("对话", "Chat")
        case .completion: return pair("补全", "Completions")
        case .model: return pair("最低", "Lowest")
        }
    }
    public func source(_ origin: ReadingSource) -> String {
        switch origin {
        case .rpc: return "Codex RPC"
        case .session: return pair("Codex 本地会话", "Codex Session")
        case .agy: return "agy · Gemini"
        case .github: return "GitHub CLI"
        case .orca: return pair("Orca 记录", "Orca History")
        case .manual: return pair("手动校准", "Manual")
        case .missing: return self[.missing]
        case .expired: return self[.expired]
        case .preview: return self[.preview]
        case .custom(let label): return label
        }
    }
    public func method(_ service: Service) -> String {
        switch service {
        case .codex: return pair("Codex RPC · 本地会话 · Orca 记录", "Codex RPC · Session · Orca History")
        case .antigravity: return pair("agy · Orca 记录", "agy · Orca History")
        case .copilot: return pair("GitHub CLI · Orca 记录", "GitHub CLI · Orca History")
        case .gemini: return pair("Orca 记录 · 各模型最低剩余", "Orca History · Lowest across models")
        case .opencode: return pair("Orca 记录 · OpenCode Go", "Orca History · OpenCode Go")
        case .cursor: return pair("Orca 记录 · 账单周期", "Orca History · Billing cycle")
        case .claude: return pair("Orca 记录 · Claude Code", "Orca History · Claude Code")
        }
    }

    public func countdown(_ reading: Reading, at now: Date) -> String {
        guard let reset = reading.reset else { return "—" }
        let minutes = max(0, Int(ceil(reset.timeIntervalSince(now) / 60)))
        let hours = minutes / 60
        if hours >= 24 { return pair("\(hours/24)天 \(hours%24)时", "\(hours/24)d \(hours%24)h") }
        if hours > 0 { return pair("\(hours)时 \(minutes%60)分", "\(hours)h \(minutes%60)m") }
        return pair("\(minutes)分", "\(minutes)m")
    }
    public func warning(_ warning: RefreshWarning, calendar: Calendar, now: Date) -> String {
        let reason = self[warning.failed ? .failed : .stale]
        guard let date = warning.updated else { return reason }
        let stamp =
            calendar.isDate(date, inSameDayAs: now)
            ? time(date, calendar: calendar) : timestamp(date, calendar: calendar)
        return pair("上次更新 ", "Last updated ") + stamp + " · " + reason
    }

    public func weekday(_ date: Date, today: Date, calendar: Calendar) -> String {
        if calendar.isDate(date, inSameDayAs: today) { return self[.today] }
        let names =
            self == .chinese
            ? ["日", "一", "二", "三", "四", "五", "六"]
            : ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        return names[calendar.component(.weekday, from: date) - 1]
    }
    public func date(_ date: Date, calendar: Calendar) -> String {
        let month = calendar.component(.month, from: date)
        let day = calendar.component(.day, from: date)
        if self == .chinese { return "\(month)/\(day)" }
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return "\(months[month - 1]) \(day)"
    }
    public func time(_ date: Date, calendar: Calendar, seconds: Bool = false) -> String {
        let hm = String(
            format: "%02d:%02d", calendar.component(.hour, from: date),
            calendar.component(.minute, from: date))
        return seconds ? hm + String(format: ":%02d", calendar.component(.second, from: date)) : hm
    }
    public func timestamp(_ value: Date, calendar: Calendar, sampled: Bool = false) -> String {
        let day = date(value, calendar: calendar)
        let year = calendar.component(.year, from: value)
        let label = sampled ? day : pair("\(year)/\(day)", "\(day), \(year)")
        return label + " " + time(value, calendar: calendar, seconds: sampled)
    }
    public func dayDetails(_ day: Horizon.Day, calendar: Calendar) -> String {
        let heading = date(day.date, calendar: calendar)
        let lines = day.events.map { event in
            "\(time(event.date, calendar: calendar))  \(event.service.rawValue) · \(period(event.period, for: event.service))"
        }
        return heading + "\n" + (lines.isEmpty ? self[.noEvents] : lines.joined(separator: "\n"))
    }
}
