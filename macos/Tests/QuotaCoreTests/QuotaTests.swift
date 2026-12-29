import XCTest

@testable import QuotaCore

final class QuotaTests: XCTestCase {
    var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return c
    }
    func date(_ day: Int) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: day))! }
    func testCountdown() {
        let now = date(28)
        for (delta, s) in [
            (-1, "0m"), (0, "0m"), (1, "1m"), (3600, "1h 0m"), (15600, "4h 20m"), (583200, "6d 18h"),
        ] {
            XCTAssertEqual(Reading(20, now.addingTimeInterval(Double(delta))).countdown(at: now), s)
        }
        XCTAssertEqual(Reading(0, nil).countdown(at: now), "—")
    }
    func testBoundaries() {
        XCTAssertEqual(
            [-1, 0, 0.49, 99.5, 102, Double.nan].map { Reading($0, nil).remaining }, [0, 0, 0, 100, 100, 0])
    }
    func testPartialAndExpired() {
        var c = Calibration()
        c.values = [.short: Reading(41, date(29)), .week: Reading(20, date(30))]
        let live = Snapshot([.week: Reading(96, date(35))], "sample", date(28))
        XCTAssertEqual(live.resolve(.week, calibration: c, at: date(28)).0?.remaining, 96)
        XCTAssertEqual(live.resolve(.short, calibration: c, at: date(28)).0?.remaining, 41)
        XCTAssertNil(live.resolve(.short, calibration: c, at: date(29)).0)
        c.automatic = false
        XCTAssertEqual(live.resolve(.week, calibration: c, at: date(28)).0?.remaining, 20)
    }
    func testCodexPrimaryWeekly() throws {
        let data = Data(
            #"{"timestamp":"2026-12-28T11:58:08.093Z","type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":{"window_minutes":10080,"used_percent":4,"resets_at":1799021039},"secondary":null}}}"#
                .utf8)
        let result = try XCTUnwrap(CodexProvider.decode(data))
        XCTAssertNil(result.values[.short])
        XCTAssertEqual(result.values[.week]?.remaining, 96)
    }
    func testGeminiOnly() {
        let data = Data(
            #"{"command":{"data":{"groups":[{"buckets":[{"id":"gemini-weekly","remaining_fraction":0.955,"reset_time":"2026-12-30T08:25:07Z"},{"id":"gemini-5h","remaining_fraction":1},{"id":"3p-weekly","remaining_fraction":0}]}]}}}"#
                .utf8)
        let result = AntigravityProvider.decode(data)
        XCTAssertEqual(result.values[.week]?.remaining, 96)
        XCTAssertNotNil(result.values[.week]?.reset)
        XCTAssertEqual(result.values[.short]?.remaining, 100)
    }
    func testHorizonCrossesNewYear() {
        let ribbon = Horizon(
            now: date(28),
            events: [ResetEvent(.codex, .week, date(35)), ResetEvent(.claude, .month, date(36))],
            calendar: cal)
        XCTAssertEqual(ribbon.days.map { cal.component(.day, from: $0.date) }, [28, 29, 30, 31, 1, 2, 3, 4])
        XCTAssertEqual(cal.component(.year, from: ribbon.days.last!.date), 2027)
        XCTAssertEqual(ribbon.days[7].events.map(\.service), [.codex])
        XCTAssertEqual(ribbon.upcoming.count, 2)
    }
    func testHorizonDSTAndLeapDay() {
        var c = cal
        c.timeZone = TimeZone(identifier: "America/New_York")!
        for (month, day, expected) in [
            (2, 28, [28, 29, 1, 2, 3, 4, 5, 6]), (3, 9, [9, 10, 11, 12, 13, 14, 15, 16]),
        ] {
            let now = c.date(from: DateComponents(year: 2024, month: month, day: day, hour: 23))!
            let h = Horizon(now: now, events: [], calendar: c)
            XCTAssertEqual(h.days.map { c.component(.day, from: $0.date) }, expected)
            XCTAssertTrue(h.days.allSatisfy { c.component(.hour, from: $0.date) == 0 })
        }
    }
    func testMultiAgentSameDaySorted() {
        let now = date(31)
        let events =
            [Service.codex, .claude, .antigravity, .cursor].enumerated().map {
                ResetEvent($0.element, .week, now.addingTimeInterval(Double(4 - $0.offset)))
            } + [ResetEvent(.codex, .short, now.addingTimeInterval(5)), ResetEvent(.claude, .short, now)]
        let ribbon = Horizon(now: now, events: events, calendar: cal)
        XCTAssertEqual(
            ribbon.days[0].events.map(\.service), [.cursor, .antigravity, .claude, .codex, .codex])
    }
    func testRegistryAndDetection() {
        XCTAssertEqual(Set(AgentRegistry().providers.keys), Set(Service.allCases))
        let empty = LocalProvider(.gemini, roots: [], apps: [])
        XCTAssertFalse(empty.installed)
        XCTAssertTrue(LocalProvider(.opencode, roots: [], apps: []).method.contains("Go"))
    }
    func testCodexRPC() {
        let data = Data(
            #"{"result":{"rateLimitsByLimitId":{"codex":{"primary":{"usedPercent":12,"windowDurationMins":10080},"secondary":{"usedPercent":72,"windowDurationMins":300,"resetsAt":1900000000}}},"rateLimits":{"limitId":"other"}}}"#
                .utf8)
        let snap = CodexProvider.rpc(data)
        XCTAssertEqual(snap?.values[.short]?.remaining, 28)
        XCTAssertEqual(snap?.values[.week]?.remaining, 88)
        XCTAssertEqual(snap?.values[.short]?.reset?.timeIntervalSince1970, 1_900_000_000)
        XCTAssertNil(
            CodexProvider.rpc(
                Data(
                    #"{"result":{"rateLimits":{"primary":{"usedPercent":true,"windowDurationMins":300}}}}"#
                        .utf8)))
    }
    func testCopilot() {
        let json = Data(
            #"{"quota_reset_date":"2027-01-01","quota_snapshots":{"premium_interactions":{"percent_remaining":42},"chat":{"entitlement":50,"remaining":15},"completions":{"unlimited":true,"percent_remaining":100}}}"#
                .utf8)
        let shot = LocalProvider.copilot(json)
        XCTAssertEqual(shot?.values[.credits]?.remaining, 42)
        XCTAssertEqual(shot?.values[.chat]?.remaining, 30)
        XCTAssertNil(shot?.values[.completion])
        XCTAssertNotNil(shot?.values[.credits]?.reset)
        XCTAssertNil(LocalProvider.copilot(Data("{}".utf8)))
    }
    func testNoResetAndStaleSamples() {
        let now = date(29)
        let snap = Snapshot([.short: Reading(12, nil), .week: Reading(70, date(32))], "RPC", now)
        XCTAssertNotNil(snap.resolve(.short, calibration: Calibration(), at: now.addingTimeInterval(2699)).0)
        XCTAssertNil(snap.resolve(.short, calibration: Calibration(), at: now.addingTimeInterval(2700)).0)
        XCTAssertNil(snap.resolve(.week, calibration: Calibration(), at: date(30)).0)
    }
    func testHistory() {
        let now = Date(timeIntervalSince1970: 2000)
        for (key, minutes, agent, period) in [
            ("claude|default|session", 300, Service.claude, Period.short),
            ("cursor|default|Cursor Models", 44640, .cursor, .models),
            ("opencode-go|default|monthly", 43200, .opencode, .month),
            ("copilot|default|AIC", 43200, .copilot, .credits),
            ("antigravity|default|gemini-5h", 300, .antigravity, .short),
            ("codex|default|weekly", 10080, .codex, .week),
            ("gemini|default|Flash", 60, .gemini, .model),
        ] {
            let d = Data(
                #"{"version":1,"series":{"local|\#(key)":{"windowMinutes":\#(minutes),"points":[[1800,1,2900],[1900,30,3000]]}}}"#
                    .utf8)
            let snap = OrcaHistory.decode(d, for: agent, now: now)
            XCTAssertEqual(snap.values[period]?.remaining, 70)
            XCTAssertEqual(snap.observed.timeIntervalSince1970, 1900)
            XCTAssertTrue(
                OrcaHistory.decode(d, for: agent, now: Date(timeIntervalSince1970: 3000)).values.isEmpty)
        }
    }
    func testHistoryAccountIsolation() {
        let d = Data(
            #"{"version":1,"series":{"local|claude|a|session":{"windowMinutes":300,"points":[[1900,30,3000]]},"local|claude|b|weekly":{"windowMinutes":10080,"points":[[1900,60,3000]]},"remote|codex|b|weekly":{"windowMinutes":10080,"points":[[1900,60,3000]]}}}"#
                .utf8)
        for agent in [Service.claude, .codex] {
            XCTAssertTrue(
                OrcaHistory.decode(d, for: agent, now: Date(timeIntervalSince1970: 2000)).values.isEmpty)
        }
    }
    func testPreferences() throws {
        let name = "test." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let prefs = Preferences(defaults)
        var c = Calibration()
        c.enabled = true
        c.values = [.short: Reading(22, date(29))]
        prefs.settings = [.claude: c]
        prefs.order = [.claude, .claude, .codex]
        XCTAssertEqual(Preferences(defaults).settings[.claude], c)
        XCTAssertEqual(Preferences(defaults).order.count, Service.allCases.count)
        XCTAssertEqual(Preferences(defaults).order.first, .claude)
        defaults.set(Data(#"["Codex",{"automatic":true,"values":[]}]"#.utf8), forKey: "calibration")
        XCTAssertEqual(prefs.settings[.codex], Calibration())
    }
}

extension QuotaTests {
    func testDisabledBucketsAndInvalidData() {
        let data = Data(
            #"{"command":{"data":{"groups":[{"buckets":[{"id":"gemini-weekly","disabled":true,"remaining_fraction":1},{"id":"gemini-5h","remaining_fraction":false}]}]}}}"#
                .utf8)
        XCTAssertTrue(AntigravityProvider.decode(data).values.isEmpty)
        XCTAssertNil(CodexProvider.decode(Data("{}".utf8)))
        XCTAssertNil(
            CodexProvider.rpc(
                Data(
                    #"{"result":{"rateLimits":{"limitId":"other","primary":{"windowDurationMins":300,"usedPercent":1}}}}"#
                        .utf8)))
    }
    func testGeminiModelMinimumAndExpiry() {
        let data = Data(
            #"{"version":1,"series":{"local|gemini|a|Pro":{"windowMinutes":60,"points":[[1900,11,3100]]},"local|gemini|a|Flash":{"windowMinutes":60,"points":[[1800,74,2900]]}}}"#
                .utf8)
        XCTAssertEqual(
            OrcaHistory.decode(data, for: .gemini, now: Date(timeIntervalSince1970: 2000)).values[.model]?
                .remaining, 26)
        XCTAssertEqual(
            OrcaHistory.decode(data, for: .gemini, now: Date(timeIntervalSince1970: 2900)).values[.model]?
                .remaining, 89)
    }
    func testHistoryInvalidAndMissingDates() {
        let data = Data(
            #"{"version":1,"series":{"local|claude|default|session":{"windowMinutes":300,"points":[[1900,90,null]]},"local|claude|default|weekly":{"windowMinutes":10080,"points":[[1900,10,160000]]}}}"#
                .utf8)
        XCTAssertEqual(
            OrcaHistory.decode(data, for: .claude, now: Date(timeIntervalSince1970: 2000)).values.count, 2)
        XCTAssertEqual(
            OrcaHistory.decode(data, for: .claude, now: Date(timeIntervalSince1970: 4600)).values.count, 1)
        XCTAssertTrue(
            OrcaHistory.decode(data, for: .claude, now: Date(timeIntervalSince1970: 90000)).values.isEmpty)
    }
    func testRegistryInjection() {
        struct TestProvider: AgentQuotaProvider {
            let service = Service.codex
            let installed = true
            let method = "Test"
            func read(allowCLI: Bool) -> Snapshot { Snapshot([.week: Reading(42, nil)], method, Date()) }
        }
        let registry = AgentRegistry([TestProvider()])
        XCTAssertEqual(registry.providers.count, 1)
        XCTAssertEqual(registry.providers[.codex]?.read(allowCLI: false).values[.week]?.remaining, 42)
    }
}

extension QuotaTests {
    func testGlassDefaultsAndUnknownPreference() throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertEqual(Preferences(defaults).glass, .clear)
        defaults.set("future", forKey: "liquidGlassStyle")
        XCTAssertEqual(Preferences(defaults).glass, .clear)
    }

    func testGlassRoundTripDoesNotChangeAgentPreferences() throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let prefs = Preferences(defaults)
        prefs.order = [.claude, .gemini]
        prefs.settings = [.claude: Calibration()]
        for style in [LiquidGlassStyle.smoked, .clear] {
            prefs.glass = style
            let saved = Preferences(defaults)
            XCTAssertEqual(saved.glass, style)
            XCTAssertEqual(saved.order.first, .claude)
            XCTAssertEqual(saved.settings[.claude], Calibration())
        }
    }

    private func withGlassPreferences(_ test: (Preferences) -> Void) throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        test(Preferences(defaults))
    }

    func testGlassPresetRecommendationsAndLegacyMigration() throws {
        try withGlassPreferences { prefs in
            XCTAssertEqual(prefs.tuning(for: prefs.glass), GlassTuning(transparency: 66, specular: 72))
            prefs.defaults.set("smoked", forKey: "liquidGlassStyle")
            XCTAssertEqual(prefs.tuning(for: prefs.glass), GlassTuning(transparency: 29, specular: 55))
        }
    }

    func testGlassTuningPersistsIndependentlyIncludingZero() throws {
        try withGlassPreferences { prefs in
            let clear = GlassTuning(transparency: 0, specular: 93)
            let smoked = GlassTuning(transparency: 100, specular: 0)
            prefs.save(clear, for: .clear)
            prefs.glass = .smoked
            prefs.save(smoked, for: .smoked)
            let reopened = Preferences(prefs.defaults)
            XCTAssertEqual(reopened.tuning(for: reopened.glass), smoked)
            XCTAssertEqual(reopened.tuning(for: .clear), clear)
        }
    }

    func testGlassClampsOnInitEditAndRead() throws {
        try withGlassPreferences { prefs in
            var value = GlassTuning(transparency: -1, specular: 101)
            XCTAssertEqual(value, GlassTuning(transparency: 0, specular: 100))
            value.transparency = .infinity
            value.specular = .nan
            XCTAssertEqual(value, GlassTuning(transparency: 100, specular: 0))
            prefs.defaults.set(["transparency": 135, "specular": -18], forKey: "liquidGlass.clear")
            XCTAssertEqual(prefs.tuning(for: .clear), value)
            prefs.defaults.set(["specular": "bad", "transparency": 51.7], forKey: "liquidGlass.smoked")
            XCTAssertEqual(prefs.tuning(for: .smoked), GlassTuning(transparency: 52, specular: 55))
        }
    }

    func testRestoreOnlyAffectsSelectedGlassPreset() throws {
        try withGlassPreferences { prefs in
            let custom = GlassTuning(transparency: 50, specular: 40)
            prefs.save(custom, for: .clear)
            prefs.save(custom, for: .smoked)
            prefs.glass = .smoked
            var tuning = prefs.tuning(for: prefs.glass)
            tuning.restore(for: prefs.glass)
            prefs.save(tuning, for: prefs.glass)
            let reopened = Preferences(prefs.defaults)
            XCTAssertEqual(reopened.glass, .smoked)
            XCTAssertEqual(reopened.tuning(for: .smoked), LiquidGlassStyle.smoked.recommended)
            XCTAssertEqual(reopened.tuning(for: .clear), custom)
        }
    }
}
