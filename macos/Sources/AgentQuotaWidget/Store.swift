import QuotaCore
import SwiftUI

extension Service {
    var tint: Color {
        switch self {
        case .codex: return Color(rgb: 0x79EBC1)
        case .antigravity: return Color(rgb: 0x8ECCFF)
        case .claude: return Color(rgb: 0xFFB28A)
        case .cursor: return Color(rgb: 0xB8AEFF)
        case .copilot: return Color(rgb: 0xB2D4F2)
        case .gemini: return Color(rgb: 0x74DDE5)
        case .opencode: return Color(rgb: 0xCFB5FF)
        }
    }
}
extension Color {
    init(rgb: UInt32) {
        self.init(
            red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255
        )
    }
    static let muted = Color(rgb: 0xEAF2FF)
}

@MainActor
final class Store: ObservableObject {
    let registry: AgentRegistry
    let prefs: Preferences
    @Published var live: [Service: AgentReadings] = [:]
    @Published var selected: Service = .codex
    private let loginItem = LoginItem()
    @Published private(set) var launchAtLogin = LoginItem().enabled
    @Published private(set) var spinning = false

    func syncLoginItem() {
        let actual = loginItem.enabled
        if actual != launchAtLogin { launchAtLogin = actual }
    }

    func setLoginItem(_ enabled: Bool) {
        defer { syncLoginItem() }
        do {
            try loginItem.setEnabled(enabled)
        } catch {
            let alert = NSAlert()
            alert.messageText = ui[.login]
            alert.informativeText =
                ui[error as? LoginItem.Failure == .approvalNeeded ? .approval : .loginError]
            alert.runModal()
        }
    }
    @Published var installed = Set<Service>()
    @Published var settings: [Service: Calibration] { didSet { prefs.settings = settings } }
    @Published var order: [Service] { didSet { prefs.order = order } }
    @Published var fetching: Set<Service> = []
    @Published var clock = Date()
    @Published var preview = false
    @Published var autoRefreshEnabled: Bool {
        didSet {
            guard autoRefreshEnabled != oldValue else { return }
            prefs.autoRefreshEnabled = autoRefreshEnabled
            if autoRefreshEnabled {
                refresh()
            } else {
                timer?.cancel()
                timer = nil
                for task in automaticTasks.values { task.cancel() }
            }
        }
    }
    @Published var desktopVisible: Bool {
        didSet { prefs.desktopVisible = desktopVisible }
    }
    @Published var pinned = UserDefaults.standard.bool(forKey: "pinned") {
        didSet { UserDefaults.standard.set(pinned, forKey: "pinned") }
    }
    var desktopShown: Bool { preview || desktopVisible }
    @Published var popupMaxHeight: CGFloat = 780
    @Published var maxHeight: CGFloat = 780
    @Published var language: LanguagePreference {
        didSet { prefs.language = language }
    }
    @Published var captureLanguage: LanguagePreference?
    @Published var systemLanguage = LanguagePreference.system.resolve()
    var choice: LanguagePreference { captureLanguage ?? language }
    var ui: UILanguage { choice == .system ? systemLanguage : choice.resolve() }

    @Published var glass: LiquidGlassStyle {
        didSet {
            prefs.glass = glass
            tuning = prefs.tuning(for: glass)
        }
    }
    @Published var tuning: GlassTuning {
        didSet { prefs.save(tuning, for: glass) }
    }
    func restoreGlass() {
        tuning.restore(for: glass)
    }
    // Capture overrides are transient and never write the user's preference.
    @Published var captureStyle: LiquidGlassStyle?
    var appearance: LiquidGlassStyle { captureStyle ?? glass }
    var optics: GlassTuning { captureStyle?.recommended ?? tuning }
    @Published var captureHover = false
    let calendar = Calendar(identifier: .gregorian)
    lazy var demo = Demo.make(calendar)
    var now: Date { preview ? demo.0 : clock }
    var visible: [Service] { preview ? Demo.order : order.filter(isEnabled) }

    init(registry: AgentRegistry = AgentRegistry(), preferences saved: Preferences = Preferences()) {
        self.registry = registry
        prefs = saved
        schedule = PollSchedule(defaults: saved.defaults)
        autoRefreshEnabled = saved.autoRefreshEnabled
        desktopVisible = saved.desktopVisible
        language = saved.language
        glass = saved.glass
        tuning = saved.tuning(for: saved.glass)
        settings = saved.settings
        order = saved.order
        detect()
    }

    func detect() {
        installed = Set(registry.providers.values.filter(\.installed).map(\.service))
    }

    func config(_ service: Service) -> Calibration { settings[service] ?? Calibration() }
    func detected(_ s: Service) -> Bool {
        installed.contains(s)
            || s.periods.contains {
                live[s]?.snapshot.resolve($0, calibration: Calibration(), at: clock).0 != nil
            }
    }
    func isEnabled(_ s: Service) -> Bool {
        config(s).enabled ?? (detected(s) || !config(s).values.isEmpty)
    }
    func setEnabled(_ s: Service, _ enabled: Bool?) {
        var c = config(s)
        c.enabled = enabled
        save(s, c)
    }
    func move(_ s: Service, by delta: Int) {
        guard let i = order.firstIndex(of: s), order.indices.contains(i + delta) else { return }
        order.swapAt(i, i + delta)
    }
    func current(_ s: Service, _ p: Period) -> (Reading?, ReadingSource) {
        (live[s]?.snapshot ?? Snapshot()).resolve(p, calibration: config(s), at: clock)
    }
    func reading(_ s: Service, _ p: Period) -> Reading? {
        preview ? demo.1[s]?.values[p] : current(s, p).0
    }
    func periods(_ s: Service) -> [Period] {
        if preview { return s.periods.filter { demo.1[s]?.values[$0] != nil } }
        return (live[s]?.snapshot ?? Snapshot()).displayedPeriods(for: s, calibration: config(s), at: clock)
    }
    func warning(_ s: Service) -> String? {
        guard !preview, let warning = live[s]?.warning(
            for: s, calibration: config(s), at: clock, autoRefreshEnabled: autoRefreshEnabled)
        else {
            return nil
        }
        return ui.warning(warning, calendar: calendar, now: clock)
    }
    func source(_ s: Service) -> String {
        if preview { return ui[.preview] }
        let origins = s.periods.compactMap { p -> ReadingSource? in
            let (reading, origin) = current(s, p)
            return reading == nil ? nil : origin
        }
        if origins.isEmpty { return ui[fetching.contains(s) ? .loading : .missing] }
        return Set(origins).count > 1 ? ui[.mixed] : ui.source(origins[0])
    }
    var horizon: Horizon {
        let events = visible.flatMap { s in
            s.periods.compactMap { p in reading(s, p)?.reset.map { ResetEvent(s, p, $0) } }
        }
        return Horizon(now: now, events: events, calendar: calendar)
    }
    var refreshing: Bool { spinning || !fetching.isEmpty }

    func manualRefresh() {
        guard !refreshing else { return }
        spinning = true
        refresh(manual: true)
        Task {
            // Finish at a full turn, even for a very fast local read.
            repeat { try? await Task.sleep(nanoseconds: 700_000_000) } while !fetching.isEmpty
            spinning = false
        }
    }
    private var schedule: PollSchedule
    private var automaticTasks: [Service: Task<PollResult, Never>] = [:]
    private(set) var timer: Task<Void, Never>?

    private func automatic(_ service: Service) -> Bool {
        config(service).automatic && config(service).enabled != false
    }

    // One timer for the nearest deadline. Wake events recheck the same slots,
    // never replay missed polls. The display clock is independent.
    private func armTimer() {
        timer?.cancel()
        timer = nil
        guard autoRefreshEnabled,
            let deadline = registry.providers.keys.filter(automatic).map({ schedule.due($0) }).min(),
            deadline != .distantFuture else { return }
        let seconds = min(7200, max(1, deadline.timeIntervalSinceNow))
        timer = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }
            catch { return }
            self?.refresh()
        }
    }

    func refresh(only target: Service? = nil, manual: Bool = false, localOnly: Bool = false) {
        // Startup, wake, timer and agent changes all pass through this gate.
        guard manual || autoRefreshEnabled || localOnly else { return }
        clock = Date()
        detect()
        for (service, provider) in registry.providers
        where (target == nil || service == target) && automatic(service) && !fetching.contains(service) {
            let reserved = !localOnly && schedule.begin(service, at: clock, manual: manual)
            // A restart during cooldown may repopulate the view from disk only.
            guard reserved || live[service] == nil else { continue }
            let allowCLI = reserved && (installed.contains(service) || config(service).enabled == true)
            fetching.insert(service)
            let task = Task.detached(priority: .utility) {
                provider.poll(allowCLI: allowCLI, manual: manual)
            }
            if !manual { automaticTasks[service] = task }
            Task {
                let result = await task.value
                automaticTasks[service] = nil
                clock = Date()
                if reserved {
                    schedule.finish(service, attempt: task.isCancelled ? .localOnly : result.attempt, at: clock)
                }
                if !task.isCancelled && automatic(service) {
                    live[service, default: AgentReadings()].record(
                        result.snapshot, for: service, at: clock, attempt: result.attempt, manual: manual)
                }
                fetching.remove(service)
                if !localOnly { armTimer() }
            }
        }
        if !localOnly { armTimer() }
    }

    func save(_ s: Service, _ value: Calibration) {
        let old = config(s)
        settings[s] = value
        if value.automatic && value.enabled != false && (!old.automatic || old.enabled != value.enabled) {
            refresh(only: s)
        }
    }
}
