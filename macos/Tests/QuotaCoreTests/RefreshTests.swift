import QuotaCore
import SwiftUI
import XCTest

@testable import AgentQuotaWidget

private struct Probe: AgentQuotaProvider {
    let service = Service.codex
    let installed = true
    let method = "Test"
    let run: @Sendable (Bool) -> Void

    func read(allowCLI: Bool) -> Snapshot { Snapshot() }

    func poll(allowCLI: Bool, manual: Bool) -> PollResult {
        if allowCLI { run(manual) }
        return PollResult(Snapshot([.week: Reading(42, nil)], .rpc, Date()), .succeeded)
    }
}

final class RefreshTests: XCTestCase {
    private func preferences() -> Preferences {
        let suite = "refresh.tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return Preferences(defaults)
    }

    func testDefaultAndPersistence() {
        let prefs = preferences()
        XCTAssertTrue(prefs.autoRefreshEnabled)
        for enabled in [false, true] {
            prefs.autoRefreshEnabled = enabled
            XCTAssertEqual(prefs.defaults.object(forKey: "autoRefreshEnabled") as? Bool, enabled)
            XCTAssertEqual(Preferences(prefs.defaults).autoRefreshEnabled, enabled)
        }
    }

    @MainActor
    func testStartupWakeAndAgentChangeDoNotConsumeFirstManualSlot() async {
        let prefs = preferences()
        prefs.autoRefreshEnabled = false
        let call = expectation(description: "manual query")
        let probe = Probe { manual in
            XCTAssertTrue(manual)
            call.fulfill()
        }
        let store = Store(registry: AgentRegistry([probe]), preferences: prefs)
        store.refresh()
        store.refresh()
        store.setEnabled(.codex, false)
        store.setEnabled(.codex, true)
        XCTAssertNil(store.timer)
        XCTAssertFalse(store.refreshing)
        XCTAssertNil(prefs.defaults.data(forKey: "quotaPollSchedule.v1"))
        store.manualRefresh()
        store.manualRefresh()
        await fulfillment(of: [call], timeout: 2)
        for _ in 0..<100 where !store.fetching.isEmpty { try? await Task.sleep(nanoseconds: 1_000_000) }
        XCTAssertEqual(store.live[.codex]?.snapshot.values[.week]?.remaining, 42)
        XCTAssertNil(store.timer)
        store.autoRefreshEnabled = true
        XCTAssertNotNil(store.timer)
        XCTAssertTrue(store.fetching.isEmpty)
        store.autoRefreshEnabled = false
        XCTAssertNil(store.timer)
        XCTAssertFalse(prefs.autoRefreshEnabled)
    }

    @MainActor
    func testEnableWhenDueAndCancelInFlight() async {
        let prefs = preferences()
        prefs.autoRefreshEnabled = false
        let started = expectation(description: "automatic query")
        let cancelled = expectation(description: "cancelled")
        let probe = Probe { manual in
            XCTAssertFalse(manual)
            started.fulfill()
            for _ in 0..<500 {
                if Task.isCancelled {
                    cancelled.fulfill()
                    return
                }
                Thread.sleep(forTimeInterval: 0.005)
            }
        }
        let store = Store(registry: AgentRegistry([probe]), preferences: prefs)
        store.autoRefreshEnabled = true
        await fulfillment(of: [started], timeout: 2)
        store.autoRefreshEnabled = false
        await fulfillment(of: [cancelled], timeout: 2)
        XCTAssertNil(store.live[.codex])
        XCTAssertNil(store.timer)
    }

    func testOnlyActualManualFailureWarnsWhenOff() {
        var readings = AgentReadings()
        let now = Date()
        let old = Snapshot([.week: Reading(47, now.addingTimeInterval(4000))], .orca,
                           now.addingTimeInterval(-2800))
        func warning() -> RefreshWarning? {
            readings.warning(for: .codex, calibration: Calibration(), at: now, autoRefreshEnabled: false)
        }
        readings.record(old, for: .codex, at: now)
        XCTAssertNil(warning())
        readings.record(Snapshot(), for: .codex, at: now, manual: true)
        XCTAssertNil(warning())
        readings.record(old, for: .codex, at: now, attempt: .failed)
        XCTAssertNil(warning())
        readings.record(old, for: .codex, at: now, attempt: .failed, manual: true)
        XCTAssertEqual(warning()?.failed, true)
        readings.record(old, for: .codex, at: now, attempt: .succeeded, manual: true)
        XCTAssertNil(warning())
    }

    @MainActor
    func testNativeFooterFitsBothLanguages() {
        let store = Store(registry: AgentRegistry([]), preferences: preferences())
        for language in [LanguagePreference.english, .zhHans] {
            store.captureLanguage = language
            XCTAssertFalse(store.ui[.autoRefreshHint].isEmpty)
            for preview in [false, true] {
                store.preview = preview
                let panel = SettingsPanel(store: store, preview: {}, close: {})
                let footer = NSHostingView(rootView: panel.footer.fixedSize())
                XCTAssertLessThanOrEqual(footer.fittingSize.width, 660)
                XCTAssertLessThanOrEqual(footer.fittingSize.height, 30)
            }
        }
    }
}
