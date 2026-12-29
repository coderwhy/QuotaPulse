import Foundation

enum OrcaHistory {
    private static func match(_ service: Service, _ key: String, _ minutes: Int) -> Period? {
        switch (service, key) {
        case (.antigravity, "gemini-5h") where minutes == 300: return .short
        case (.antigravity, "gemini-weekly") where minutes == 10080: return .week
        case (.copilot, "AIC"): return .credits
        case (.copilot, "Chat"): return .chat
        case (.copilot, "Completions"): return .completion
        case (.cursor, "Cursor Models"): return .models
        case (.cursor, "Other Models"): return .other
        case (.cursor, "plan"), (.cursor, "monthly"), (.opencode, "monthly"): return .month
        case (.gemini, _) where minutes == 60: return .model
        case (.codex, "session"), (.claude, "session"), (.opencode, "session"):
            return minutes == 300 ? .short : nil
        case (.codex, "weekly"), (.claude, "weekly"), (.opencode, "weekly"):
            return minutes == 10080 ? .week : nil
        default: return nil
        }
    }

    static func decode(_ data: Data, for service: Service, now: Date = Date()) -> Snapshot {
        let ids: [Service: String] = [
            .codex: "codex", .claude: "claude", .antigravity: "antigravity",
            .cursor: "cursor", .copilot: "copilot", .gemini: "gemini", .opencode: "opencode-go",
        ]
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            json["version"] as? Int == 1, let series = json["series"] as? [String: Any]
        else { return Snapshot() }
        var values: Pair = [:]
        var accounts = Set<String>()
        for (id, raw) in series {
            let parts = id.components(separatedBy: "|")
            guard parts.count == 4, parts[0] == "local", parts[1] == ids[service],
                !parts[2].isEmpty, !parts[3].isEmpty,
                let entry = raw as? [String: Any], let minutes = entry["windowMinutes"] as? Int, minutes > 0,
                let period = match(service, parts[3], minutes),
                let point = (entry["points"] as? [[Any]])?.last, point.count == 3,
                let seconds = number(point[0]), let used = number(point[1]), (0...100).contains(used)
            else { continue }
            let stamp = Date(timeIntervalSince1970: seconds)
            let age = now.timeIntervalSince(stamp)
            guard age >= -60, age < 86400 else { continue }
            accounts.insert(parts[2])
            let reset: Date?
            if point[2] is NSNull {
                guard age < PollSchedule.staleAfter else { continue }
                reset = nil
            } else {
                guard let value = number(point[2]), value > now.timeIntervalSince1970, value < 253_402_300_800
                else { continue }
                reset = Date(timeIntervalSince1970: value)
            }
            let reading = Reading(100 - used, reset, sampled: stamp)
            if let old = values[period] {
                if service == .gemini && old.remaining < reading.remaining { continue }
                if (service != .gemini || old.remaining == reading.remaining)
                    && (old.sampled ?? .distantPast) >= stamp
                {
                    continue
                }
            }
            values[period] = reading
        }
        // Never use a named Orca Antigravity profile as the system CLI account.
        // "default" identifies a slot, not a verified signed-in identity.
        guard accounts.count == 1, service != .antigravity || accounts.contains("default"),
            let latest = values.values.compactMap(\.sampled).max() else {
            return Snapshot()
        }
        return Snapshot(values, .orca, latest)
    }
}
