import Foundation

public enum Service: String, Codable, CaseIterable, Identifiable, Sendable {
    case codex = "Codex"
    case antigravity = "Antigravity"
    case claude = "Claude Code"
    case cursor = "Cursor"
    case copilot = "GitHub Copilot"
    case gemini = "Gemini CLI"
    case opencode = "OpenCode"
    public var id: Self { self }
    public var periods: [Period] {
        switch self {
        case .cursor: return [.month, .models, .other]
        case .copilot: return [.credits, .chat, .completion]
        case .gemini: return [.model]
        case .opencode: return [.short, .week, .month]
        default: return [.short, .week]
        }
    }
    public var code: String {
        switch self {
        case .codex: return "CX"
        case .antigravity: return "AG"
        case .claude: return "CC"
        case .cursor: return "CR"
        case .copilot: return "GH"
        case .gemini: return "GM"
        case .opencode: return "OC"
        }
    }
}

public enum Period: String, Codable, CaseIterable, Identifiable, Sendable {
    case short = "5h"
    case week = "7d"
    case month = "月度"
    case models = "自家"
    case other = "其他"
    case credits = "AIC"
    case chat = "对话"
    case completion = "补全"
    case model = "最低"
    public var id: Self { self }
    public var duration: TimeInterval {
        switch self {
        case .short: return 18000
        case .week: return 604800
        case .model: return 3600
        default: return 2_592_000
        }
    }
}

public struct Reading: Codable, Equatable, Sendable {
    public var remaining: Int
    public var reset: Date?
    public var sampled: Date?
    public init(_ value: Double, _ reset: Date?, sampled: Date? = nil) {
        remaining = value.isFinite ? Int(min(100, max(0, value)).rounded()) : 0
        self.reset = reset
        self.sampled = sampled
    }
    public func countdown(at now: Date) -> String { UILanguage.english.countdown(self, at: now) }
}

public typealias Pair = [Period: Reading]
public struct Calibration: Codable, Equatable, Sendable {
    public var automatic = true
    public var values: Pair = [:]
    public var enabled: Bool?
    public init() {}
}

public enum LiquidGlassStyle: String, CaseIterable, Sendable {
    case clear, smoked

    public var recommended: GlassTuning {
        switch self {
        case .clear: return GlassTuning(transparency: 66, specular: 72)
        case .smoked: return GlassTuning(transparency: 29, specular: 55)
        }
    }
}

public struct GlassTuning: Equatable, Sendable {
    public var transparency: Double { didSet { transparency = Self.percent(transparency) } }
    public var specular: Double { didSet { specular = Self.percent(specular) } }

    public init(transparency: Double, specular: Double) {
        self.transparency = Self.percent(transparency)
        self.specular = Self.percent(specular)
    }

    public mutating func restore(for style: LiquidGlassStyle) {
        self = style.recommended
    }

    private static func percent(_ value: Double) -> Double {
        value.isNaN ? 0 : min(100, max(0, value)).rounded()
    }
}

public struct Preferences {
    public var glass: LiquidGlassStyle {
        get { LiquidGlassStyle(rawValue: defaults.string(forKey: "liquidGlassStyle") ?? "") ?? .clear }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "liquidGlassStyle") }
    }

    // Keep the legacy style key. Each preset remembers its own two slider values.
    public func tuning(for style: LiquidGlassStyle) -> GlassTuning {
        let stored = defaults.dictionary(forKey: "liquidGlass.\(style.rawValue)")
        let recommended = style.recommended
        func percent(_ key: String, fallback: Double) -> Double {
            guard let value = stored?[key] as? Double, value.isFinite else { return fallback }
            return value
        }
        return GlassTuning(
            transparency: percent("transparency", fallback: recommended.transparency),
            specular: percent("specular", fallback: recommended.specular))
    }

    public func save(_ tuning: GlassTuning, for style: LiquidGlassStyle) {
        defaults.set(
            ["transparency": tuning.transparency, "specular": tuning.specular],
            forKey: "liquidGlass.\(style.rawValue)")
    }

    public var defaults: UserDefaults
    public init(_ defaults: UserDefaults = .standard) { self.defaults = defaults }
    public var settings: [Service: Calibration] {
        get {
            guard let data = defaults.data(forKey: "calibration") else { return [:] }
            return (try? JSONDecoder().decode([Service: Calibration].self, from: data)) ?? [:]
        }
        nonmutating set {
            if let data = try? JSONEncoder().encode(newValue) { defaults.set(data, forKey: "calibration") }
        }
    }
    public var order: [Service] {
        get {
            var seen = Set<Service>()
            let saved = defaults.stringArray(forKey: "agentOrder")?.compactMap(Service.init(rawValue:)) ?? []
            return (saved + Service.allCases).filter { seen.insert($0).inserted }
        }
        nonmutating set { defaults.set(newValue.map(\.rawValue), forKey: "agentOrder") }
    }
}

public enum ReadingSource: Hashable, Sendable {
    case rpc, session, agy, github, orca, manual, expired, missing, preview
    case custom(String)
}

public struct Snapshot: Equatable, Sendable {
    public var values: Pair
    public var source: ReadingSource
    public var observed: Date
    public init(_ values: Pair, _ label: String, _ observed: Date) {
        self.init(values, .custom(label), observed)
    }
    public init(_ values: Pair = [:], _ source: ReadingSource = .missing, _ observed: Date = .distantPast) {
        self.values = values
        self.source = source
        self.observed = observed
    }
    public func resolve(_ period: Period, calibration: Calibration, at now: Date) -> (Reading?, ReadingSource)
    {
        if calibration.automatic, let value = values[period] {
            let age = now.timeIntervalSince(value.sampled ?? observed)
            if age >= -60, age < 86400, value.reset.map({ $0 > now }) ?? (age < PollSchedule.staleAfter) {
                return (value, source)
            }
        }
        if let value = calibration.values[period], let reset = value.reset {
            return reset > now ? (value, .manual) : (nil, .expired)
        }
        return (nil, .missing)
    }
}

public struct ResetEvent: Equatable {
    public let service: Service
    public let period: Period
    public let date: Date
    public init(_ service: Service, _ period: Period, _ date: Date) {
        self.service = service
        self.period = period
        self.date = date
    }
}

public struct Horizon {
    public struct Day {
        public let date: Date
        public let events: [ResetEvent]
    }
    public let days: [Day]
    public let upcoming: [ResetEvent]
    public var summary: [ResetEvent] {
        var first = Array(upcoming.prefix(3))
        if first.count == 3, first.allSatisfy({ $0.period == .short }),
            let cycle = upcoming.first(where: { $0.period == .week || $0.period == .month })
        {
            first[2] = cycle
        }
        return first
    }

    public init(now: Date, events: [ResetEvent], calendar cal: Calendar) {
        let first = cal.startOfDay(for: now)
        let sorted = events.filter { $0.date > now }.sorted { $0.date < $1.date }
        upcoming = sorted
        days = (0..<8).map { offset in
            let date = cal.date(byAdding: .day, value: offset, to: first)!
            return Day(date: date, events: sorted.filter { cal.isDate($0.date, inSameDayAs: date) })
        }
    }
}

public enum Demo {
    public static let order: [Service] = [.codex, .antigravity, .claude, .opencode]
    public static func make(_ cal: Calendar) -> (Date, [Service: Snapshot]) {
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 16, minute: 14))!
        func sample(_ a: Double, _ b: Double, _ minutes: Int, _ hours: Int) -> Snapshot {
            Snapshot(
                [
                    .short: Reading(a, now.addingTimeInterval(Double(minutes) * 60)),
                    .week: Reading(b, now.addingTimeInterval(Double(hours) * 3600)),
                ], .preview, now)
        }
        return (
            now,
            [
                .codex: sample(78, 54, 126, 162), .antigravity: sample(93, 72, 247, 67),
                .claude: sample(18, 62, 43, 111), .opencode: sample(64, 83, 202, 39),
            ]
        )
    }
}
