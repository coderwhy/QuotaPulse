import Foundation

public struct RefreshWarning: Equatable {
    public let failed: Bool
    public let updated: Date?
}

public struct AgentReadings {
    public private(set) var snapshot = Snapshot()
    public private(set) var lastSuccess: Date?
    private var failed = false
    private var manualFailure = false

    public init() {}

    public mutating func record(
        _ result: Snapshot, for service: Service, at now: Date,
        attempt: PollResult.Attempt = .localOnly, manual: Bool = false
    ) {
        // Replace the whole snapshot. A missing window may indicate an account change.
        snapshot = result
        let dates = automaticSamples(for: service, at: now)
        failed = attempt == .failed || dates.isEmpty
        manualFailure = manual && attempt == .failed
        if let newest = dates.max() { lastSuccess = newest }
    }

    private func automaticSamples(for service: Service, at now: Date) -> [Date] {
        service.periods.compactMap {
            guard let reading = snapshot.resolve($0, calibration: Calibration(), at: now).0 else {
                return nil
            }
            return reading.sampled ?? snapshot.observed
        }
    }

    public func warning(
        for service: Service, calibration: Calibration, at now: Date, autoRefreshEnabled: Bool = true
    ) -> RefreshWarning? {
        guard calibration.automatic else { return nil }
        if !autoRefreshEnabled && !manualFailure { return nil }
        if failed { return RefreshWarning(failed: true, updated: lastSuccess) }
        guard let oldest = automaticSamples(for: service, at: now).min(),
            now.timeIntervalSince(oldest) >= PollSchedule.staleAfter
        else { return nil }
        return RefreshWarning(failed: false, updated: oldest)
    }
}

extension Snapshot {
    public func displayedPeriods(for service: Service, calibration: Calibration, at now: Date) -> [Period] {
        service.periods.filter { resolve($0, calibration: calibration, at: now).0 != nil }
    }
}
