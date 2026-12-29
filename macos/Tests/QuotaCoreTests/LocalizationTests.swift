import XCTest

@testable import QuotaCore

final class LocalizationTests: XCTestCase {
    let zh = UILanguage.chinese
    let en = UILanguage.english
    var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return cal
    }

    func testPreferences() throws {
        let suite = "QuotaPulse.tests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = Preferences(defaults)
        XCTAssertEqual(prefs.language, .system)
        for choice in LanguagePreference.allCases {
            prefs.language = choice
            XCTAssertEqual(Preferences(defaults).language, choice)
            XCTAssertEqual(defaults.string(forKey: "language"), choice.rawValue)
        }
        defaults.set("unknown", forKey: "language")
        XCTAssertEqual(prefs.language, .system)
    }

    func testFirstPreferredLanguageWins() {
        for id in ["zh-Hans", "zh-Hant", "zh-HK", "zh"] {
            XCTAssertEqual(LanguagePreference.system.resolve([id, "en"]), zh)
        }
        for ids in [["en-US"], ["ja-JP", "zh-Hans"], []] {
            XCTAssertEqual(LanguagePreference.system.resolve(ids), en)
        }
        XCTAssertEqual(LanguagePreference.zhHans.resolve(["en"]), zh)
        XCTAssertEqual(LanguagePreference.english.resolve(["zh"]), en)
    }

    func testCatalogAndCounts() {
        XCTAssertEqual(en.count(0), "0 Agents")
        XCTAssertEqual(en.count(1), "1 Agent")
        XCTAssertEqual(en.count(2), "2 Agents")
        XCTAssertEqual(zh.count(2), "2 个 Agent")
        XCTAssertEqual(zh[.timeline], "重置日程")
        XCTAssertEqual(en[.timeline], "Reset Horizon")
        for key in UILanguage.Key.allCases {
            XCTAssertFalse(en[key].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            XCTAssertNil(en[key].range(of: #"\p{sc=Han}"#, options: .regularExpression), "\(key)")
            XCTAssertNotNil(zh[key].range(of: #"\p{sc=Han}"#, options: .regularExpression), "\(key)")
        }
        for service in Service.allCases {
            let provider = LocalProvider(service)
            XCTAssertEqual(provider.method(in: en), en.method(service))
            XCTAssertTrue(provider.method(in: zh).contains("Orca 记录"))
            for text in [en.method(service)] + service.periods.map({ en.period($0, for: service) }) {
                XCTAssertFalse(text.isEmpty)
                XCTAssertNil(text.range(of: #"\p{sc=Han}"#, options: .regularExpression))
            }
        }
        XCTAssertEqual(en.period(.month, for: .cursor), "Plan")
        XCTAssertEqual(en.period(.month, for: .opencode), "Monthly")
    }

    func testSourceSwitchWithoutReload() {
        let now = Date()
        let snap = Snapshot([.week: Reading(10, nil)], .session, now)
        var config = Calibration()
        config.values[.short] = Reading(70, now.addingTimeInterval(60))
        let auto = snap.resolve(.week, calibration: config, at: now).1
        let manual = snap.resolve(.short, calibration: config, at: now).1
        XCTAssertEqual(zh.source(auto), "Codex 本地会话")
        XCTAssertEqual(en.source(auto), "Codex Session")
        XCTAssertEqual(zh.source(manual), "手动校准")
        XCTAssertEqual(en.source(manual), "Manual")
        XCTAssertEqual(en.source(.orca), "Orca History")
        XCTAssertEqual(snap.resolve(.short, calibration: config, at: now.addingTimeInterval(60)).1, .expired)
    }

    func testDatesAndHoverAcrossNewYear() throws {
        let cal = calendar
        let now = try XCTUnwrap(
            cal.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 7, minute: 32)))
        let next = try XCTUnwrap(cal.date(byAdding: .day, value: 7, to: now))
        let days = Horizon(now: now, events: [ResetEvent(.cursor, .month, next)], calendar: cal).days
        XCTAssertEqual(
            days.map { zh.weekday($0.date, today: now, calendar: cal) },
            ["今天", "三", "四", "五", "六", "日", "一", "二"])
        XCTAssertEqual(
            days.map { en.weekday($0.date, today: now, calendar: cal) },
            ["Today", "Wed", "Thu", "Fri", "Sat", "Sun", "Mon", "Tue"])
        XCTAssertEqual(en.timestamp(now, calendar: cal, sampled: true), "Dec 29 07:32:00")
        XCTAssertEqual(zh.timestamp(next, calendar: cal), "2027/1/5 07:32")
        XCTAssertEqual(en.dayDetails(days[7], calendar: cal), "Jan 5\n07:32  Cursor · Plan")
        XCTAssertEqual(zh.dayDetails(days[7], calendar: cal), "1/5\n07:32  Cursor · 账期")
        XCTAssertTrue(en.dayDetails(days[0], calendar: cal).contains(en[.noEvents]))
        XCTAssertEqual(zh.countdown(Reading(10, next), at: now), "7天 0时")
        XCTAssertEqual(en.countdown(Reading(10, next), at: now), "7d 0h")
    }
}
