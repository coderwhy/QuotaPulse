import ServiceManagement
import XCTest

@testable import QuotaCore

final class DisplayTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let cal = Calendar(identifier: .gregorian)
    var reading: Reading { Reading(97, now.addingTimeInterval(3600)) }

    func testSubscriptionAndManualOverride() {
        var config = Calibration()
        let weekly = Snapshot([.week: reading], .rpc, now)
        XCTAssertEqual(weekly.displayedPeriods(for: .codex, calibration: config, at: now), [.week])
        config.values[.short] = reading
        XCTAssertEqual(weekly.displayedPeriods(for: .codex, calibration: config, at: now), [.short, .week])
        config.values[.short] = Reading(15, now)
        XCTAssertEqual(weekly.displayedPeriods(for: .codex, calibration: config, at: now), [.week])
        let both = Snapshot([.week: reading, .short: Reading(0, nil)], .rpc, now)
        for agent in [Service.codex, .antigravity] {
            XCTAssertEqual(both.displayedPeriods(for: agent, calibration: config, at: now), [.short, .week])
        }
    }

    func testEmptyCardAndManualOnly() {
        var config = Calibration()
        let weekly = Snapshot([.week: reading], .rpc, now)
        for agent in Service.allCases {
            XCTAssertTrue(Snapshot().displayedPeriods(for: agent, calibration: config, at: now).isEmpty)
        }
        config.automatic = false
        XCTAssertTrue(weekly.displayedPeriods(for: .codex, calibration: config, at: now).isEmpty)
        config.values[.short] = reading
        XCTAssertEqual(weekly.displayedPeriods(for: .codex, calibration: config, at: now), [.short])
        XCTAssertEqual(UILanguage.chinese[.calibrate], "暂无数据 · 点击校准")
        XCTAssertEqual(UILanguage.english[.calibrate], "No data · Click to calibrate")
        XCTAssertEqual(UILanguage.chinese[.missing], "暂无数据")
    }

    func horizon(_ periods: [Period]) -> Horizon {
        let events = periods.enumerated().map { index, period in
            ResetEvent(.opencode, period, now.addingTimeInterval(Double(index + 1) * 60))
        }
        return Horizon(now: now, events: events.reversed(), calendar: cal)
    }

    func testSummaryReservesNearestCycleAndKeepsDots() {
        for cycle in [Period.week, .month] {
            let h = horizon([.short, .short, .short, .short, cycle, .week])
            XCTAssertEqual(h.summary, [h.upcoming[0], h.upcoming[1], h.upcoming[4]])
            XCTAssertEqual(h.days.flatMap(\.events), h.upcoming)
        }
    }

    func testSummaryOtherwisePreservesOrder() {
        for periods: [Period] in [
            [], [.short], [.week, .short], [.short, .week, .short, .month],
            [.short, .short, .short, .short],
        ] {
            let h = horizon(periods)
            XCTAssertEqual(h.summary, Array(h.upcoming.prefix(3)))
        }
    }

    func testCompactCountdown() {
        for (minutes, zh, en) in [(9900, "6天 21时", "6d 21h"), (172, "2时 52分", "2h 52m"), (43, "43分", "43m")] {
            let value = Reading(50, now.addingTimeInterval(Double(minutes * 60)))
            XCTAssertEqual(UILanguage.chinese.countdown(value, at: now), zh)
            XCTAssertEqual(UILanguage.english.countdown(value, at: now), en)
        }
    }

    func testFreshnessPerWindowAndExpiry() {
        var readings = AgentReadings()
        let old = Reading(60, now.addingTimeInterval(100), sampled: now.addingTimeInterval(-2699))
        readings.record(Snapshot([.week: reading, .short: old], .orca, now), for: .codex, at: now)
        func warning(_ seconds: Double) -> RefreshWarning? {
            readings.warning(for: .codex, calibration: Calibration(), at: now.addingTimeInterval(seconds))
        }
        XCTAssertNil(warning(0))
        XCTAssertEqual(warning(1), RefreshWarning(failed: false, updated: old.sampled))
        XCTAssertNil(warning(100))
    }

    func testFailureRecoveryAndManualSilence() throws {
        var readings = AgentReadings()
        var config = Calibration()
        func warning() -> RefreshWarning? { readings.warning(for: .codex, calibration: config, at: now) }
        XCTAssertNil(warning())
        readings.record(Snapshot(), for: .codex, at: now)
        XCTAssertEqual(warning(), RefreshWarning(failed: true, updated: nil))
        let healthy = Snapshot([.week: reading], .rpc, now)
        readings.record(healthy, for: .codex, at: now)
        XCTAssertNil(warning())
        readings.record(Snapshot(), for: .codex, at: now)
        let failure = try XCTUnwrap(warning())
        XCTAssertEqual(failure, RefreshWarning(failed: true, updated: now))
        XCTAssertTrue(
            UILanguage.english.warning(failure, calendar: cal, now: now).hasSuffix(" · Refresh failed"))
        XCTAssertTrue(UILanguage.chinese.warning(failure, calendar: cal, now: now).hasPrefix("上次更新 "))
        XCTAssertTrue(readings.snapshot.values.isEmpty)
        config.automatic = false
        XCTAssertNil(warning())
    }

    func testLoginReadBackAndIdempotentToggle() throws {
        var status = SMAppService.Status.notRegistered
        var changes = 0
        let login = LoginItem(
            status: { status },
            register: {
                status = .enabled
                changes += 1
            },
            unregister: {
                status = .notRegistered
                changes += 1
            })
        XCTAssertFalse(login.enabled)
        try login.setEnabled(true)
        try login.setEnabled(true)
        XCTAssertTrue(login.enabled)
        try login.setEnabled(false)
        XCTAssertFalse(login.enabled)
        XCTAssertEqual(changes, 2)
        status = .enabled
        XCTAssertTrue(login.enabled)
    }

    func testLoginCannotReportFalseSuccess() {
        var status = SMAppService.Status.notRegistered
        let login = LoginItem(status: { status }, register: {}, unregister: {})
        XCTAssertThrowsError(try login.setEnabled(true))
        status = .requiresApproval
        XCTAssertThrowsError(try login.setEnabled(true))
        XCTAssertFalse(login.enabled)
        status = .enabled
        XCTAssertThrowsError(try login.setEnabled(false))
        XCTAssertTrue(login.enabled)
    }
}
