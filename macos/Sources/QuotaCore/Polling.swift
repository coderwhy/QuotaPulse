import Foundation

extension Preferences {
    public var autoRefreshEnabled: Bool {
        get { defaults.object(forKey: "autoRefreshEnabled") as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: "autoRefreshEnabled") }
    }
}

public struct PollResult: Sendable {
    public enum Attempt: Sendable { case localOnly, succeeded, failed }
    public let snapshot: Snapshot
    public let attempt: Attempt
    public init(_ snapshot: Snapshot, _ attempt: Attempt) {
        self.snapshot = snapshot
        self.attempt = attempt
    }
}

// Main-actor callers reserve a slot before starting work. Persist only deadlines
// and failure counts, never an account, command response or quota reading.
public struct PollSchedule {
    public static let interval: TimeInterval = 20 * 60
    public static let staleAfter: TimeInterval = 45 * 60
    public static let manualCooldown: TimeInterval = 60

    private struct Slot: Codable {
        var automatic = Date.distantPast
        var manual = Date.distantPast
        var failures = 0
    }

    private let defaults: UserDefaults
    private var slots: [Service: Slot]
    private var busy = Set<Service>()
    private static let key = "quotaPollSchedule.v1"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        slots = defaults.data(forKey: Self.key).flatMap {
            try? JSONDecoder().decode([Service: Slot].self, from: $0)
        } ?? [:]
    }

    private mutating func save(_ slot: Slot, for service: Service) {
        slots[service] = slot
        if let data = try? JSONEncoder().encode(slots) { defaults.set(data, forKey: Self.key) }
    }

    public func due(_ service: Service, manual: Bool = false) -> Date {
        if busy.contains(service) { return .distantFuture }
        guard let slot = slots[service] else { return .distantPast }
        return manual && slot.failures == 0 ? slot.manual : slot.automatic
    }

    public mutating func begin(_ service: Service, at now: Date, manual: Bool = false) -> Bool {
        guard now >= due(service, manual: manual) else { return false }
        busy.insert(service)
        var slot = slots[service] ?? Slot()
        slot.automatic = now.addingTimeInterval(Self.interval)
        slot.manual = now.addingTimeInterval(Self.manualCooldown)
        save(slot, for: service)
        return true
    }

    public mutating func finish(
        _ service: Service, attempt: PollResult.Attempt, at now: Date,
        jitter: TimeInterval = .random(in: 0...60)
    ) {
        guard busy.remove(service) != nil, var slot = slots[service] else { return }
        switch attempt {
        case .succeeded: slot.failures = 0
        case .failed: slot.failures = min(3, slot.failures + 1)
        case .localOnly: break // A cached fallback cannot clear a failed command.
        }
        let multiplier = slot.failures >= 3 ? 4 : (slot.failures == 2 ? 2 : 1)
        let delay = Self.interval * Double(multiplier)
        slot.automatic = now.addingTimeInterval(delay + min(60, max(0, jitter)))
        slot.manual = now.addingTimeInterval(Self.manualCooldown)
        save(slot, for: service)
    }
}
