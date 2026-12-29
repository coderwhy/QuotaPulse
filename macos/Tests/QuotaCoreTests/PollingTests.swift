import XCTest

@testable import QuotaCore

final class PollingTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 10_000)
    private var defaults: UserDefaults {
        let suite = "polling.\(UUID().uuidString)"
        let store = UserDefaults(suiteName: suite)!
        addTeardownBlock { store.removePersistentDomain(forName: suite) }
        return store
    }

    private func history(age: Double, account: String = "default", reset: String = "30000") -> Snapshot {
        let json = """
            {"version":1,"series":{"local|antigravity|\(account)|gemini-5h":{
              "windowMinutes":300,"points":[[\(now.timeIntervalSince1970 - age),24,\(reset)]]}}}
            """
        return OrcaHistory.decode(Data(json.utf8), for: .antigravity, now: now)
    }

    func testNewOrcaPointSkipsCommand() {
        let result = LocalProvider.select(
            .antigravity, history: history(age: 1199), allowCLI: true, manual: false, now: now
        ) {
            XCTFail("A fresh local point must not launch agy")
            return nil
        }
        XCTAssertEqual(result.attempt, .localOnly)
        XCTAssertEqual(result.snapshot.source, .orca)
        XCTAssertEqual(result.snapshot.values[.short]?.remaining, 76)
    }

    func testNamedProfileAndExpiredResetCannotSuppressLiveRead() {
        for cached in [history(age: 1, account: "other"), history(age: 1, reset: "9999")] {
            XCTAssertTrue(cached.values.isEmpty)
            let result = LocalProvider.select(
                .antigravity, history: cached, allowCLI: true, manual: false, now: now
            ) { Snapshot([.week: Reading(85, nil)], .agy, self.now) }
            XCTAssertEqual(result.attempt, .succeeded)
        }
    }

    func testStaleHistoryAndManualRefreshTryOnceAndPreserveFailures() {
        var calls = 0
        for manual in [false, true] {
            let result = LocalProvider.select(
                .antigravity, history: history(age: manual ? 2 : 1200),
                allowCLI: true, manual: manual, now: now
            ) {
                calls += 1
                return Snapshot()
            }
            XCTAssertEqual(result.attempt, .failed)
            XCTAssertEqual(result.snapshot.source, .orca)
        }
        XCTAssertEqual(calls, 2)
    }

    func testCodexAndLocalOnlyPaths() {
        let session = Snapshot([.week: Reading(77, nil)], .session, now)
        let result = LocalProvider.select(
            .codex, history: Snapshot(), session: session, allowCLI: true, manual: false, now: now
        ) { XCTFail("Fresh local session should skip RPC"); return nil }
        XCTAssertEqual(result.snapshot, session)
        _ = LocalProvider.select(
            .antigravity, history: Snapshot(), allowCLI: false, manual: true, now: now
        ) { XCTFail("Local-only reads must never invoke the CLI"); return nil }
    }

    func testSingleFlightJitterWakeAndRestart() {
        let store = defaults
        var schedule = PollSchedule(defaults: store)
        XCTAssertTrue(schedule.begin(.antigravity, at: now))
        XCTAssertFalse(schedule.begin(.antigravity, at: now.addingTimeInterval(9999), manual: true))
        XCTAssertTrue(schedule.begin(.codex, at: now))
        schedule.finish(.antigravity, attempt: .succeeded, at: now, jitter: 60)
        schedule.finish(.codex, attempt: .localOnly, at: now, jitter: 0)
        var restored = PollSchedule(defaults: store)
        XCTAssertEqual(restored.due(.codex), now.addingTimeInterval(1200))
        XCTAssertFalse(restored.begin(.antigravity, at: now.addingTimeInterval(1259)))
        XCTAssertTrue(restored.begin(.antigravity, at: now.addingTimeInterval(1260)))
    }

    func testManualCooldown() {
        var schedule = PollSchedule(defaults: defaults)
        XCTAssertTrue(schedule.begin(.antigravity, at: now, manual: true))
        schedule.finish(.antigravity, attempt: .succeeded, at: now)
        XCTAssertFalse(schedule.begin(.antigravity, at: now.addingTimeInterval(59), manual: true))
        XCTAssertTrue(schedule.begin(.antigravity, at: now.addingTimeInterval(60), manual: true))
    }

    func testBackoffBlocksManualRetryAndSurvivesRestart() {
        let store = defaults
        var schedule = PollSchedule(defaults: store)
        var time = now
        for seconds: Double in [1200, 2400, 4800, 4800] {
            XCTAssertTrue(schedule.begin(.antigravity, at: time))
            schedule.finish(.antigravity, attempt: .failed, at: time, jitter: 0)
            schedule = PollSchedule(defaults: store)
            time.addTimeInterval(seconds)
            XCTAssertEqual(schedule.due(.antigravity), time)
            XCTAssertFalse(schedule.begin(.antigravity, at: time.addingTimeInterval(-1), manual: true))
        }
        XCTAssertTrue(schedule.begin(.antigravity, at: time))
        schedule.finish(.antigravity, attempt: .succeeded, at: time, jitter: 0)
        XCTAssertEqual(schedule.due(.antigravity), time.addingTimeInterval(1200))
    }

    func testUnknownResetSurvivesNormalCycle() {
        XCTAssertFalse(history(age: 2699, reset: "null").values.isEmpty)
        XCTAssertTrue(history(age: 2700, reset: "null").values.isEmpty)
    }
}
