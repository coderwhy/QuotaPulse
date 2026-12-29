import Darwin
import Foundation

func instant(_ raw: String) -> Date? {
    let format = ISO8601DateFormatter()
    if let date = format.date(from: raw) { return date }
    format.formatOptions.insert(.withFractionalSeconds)
    return format.date(from: raw)
}

public struct CodexProvider {
    private let root: URL
    public init(
        root: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions")
    ) {
        self.root = root
    }

    public static func decode(_ line: Data) -> Snapshot? {
        guard let event = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
            event["type"] as? String == "event_msg",
            let payload = event["payload"] as? [String: Any], payload["type"] as? String == "token_count",
            let limits = payload["rate_limits"] as? [String: Any],
            (limits["limit_id"] as? String ?? "codex") == "codex",
            let stamp = event["timestamp"] as? String, let observed = instant(stamp)
        else { return nil }
        var values: Pair = [:]
        for key in ["primary", "secondary"] {
            guard let entry = limits[key] as? [String: Any],
                let duration = entry["window_minutes"] as? Int,
                let used = number(entry["used_percent"]), (0...100).contains(used),
                let seconds = number(entry["resets_at"]), seconds < 253_402_300_800,
                let period = [300: Period.short, 10080: .week][duration]
            else { continue }
            values[period] = Reading(100 - used, Date(timeIntervalSince1970: seconds))
        }
        return Snapshot(values, .session, observed)
    }

    // Read only recent file tails, decode quota events only. Never merge accounts across events.
    public func read() -> Snapshot {
        let now = Date()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy/MM/dd"
        let folders = Set([-86400.0, 0, 86400].map { formatter.string(from: now.addingTimeInterval($0)) })
        var files: [(URL, Date)] = []
        for folder in folders {
            let dir = root.appendingPathComponent(folder)
            let urls = try? FileManager.default.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [
                    .contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey,
                ])
            for url in urls ?? []
            where url.pathExtension == "jsonl" && url.lastPathComponent.hasPrefix("rollout-") {
                guard
                    let info = try? url.resourceValues(forKeys: [
                        .contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey,
                    ]),
                    info.isRegularFile == true, info.isSymbolicLink == false,
                    let mtime = info.contentModificationDate, now.timeIntervalSince(mtime) < 86400
                else { continue }
                files.append((url, mtime))
            }
        }
        var best = Snapshot()
        let marker = Data("\"rate_limits\"".utf8)
        for (url, mtime) in files.sorted(by: { $0.1 > $1.1 }).prefix(16) {
            if mtime < best.observed { break }
            guard let file = try? FileHandle(forReadingFrom: url) else { continue }
            defer { try? file.close() }
            guard let size = try? file.seekToEnd() else { continue }
            do {
                try file.seek(toOffset: size > 1_048_576 ? size - 1_048_576 : 0)
                var data = try file.read(upToCount: 1_048_576) ?? Data()
                while let range = data.range(of: marker, options: .backwards) {
                    let start = data[..<range.lowerBound].lastIndex(of: 10).map { $0 + 1 } ?? data.startIndex
                    let end = data[range.upperBound...].firstIndex(of: 10) ?? data.endIndex
                    if end - start < 65536, let result = Self.decode(data[start..<end]),
                        result.observed <= now.addingTimeInterval(60),
                        now.timeIntervalSince(result.observed) < 86400
                    {
                        if result.observed > best.observed { best = result }
                        break
                    }
                    data = data[..<start]
                }
            } catch { continue }
        }
        return best
    }
}

public struct AntigravityProvider {
    public init() {}
    public static func decode(_ data: Data, now: Date = Date()) -> Snapshot {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let command = json["command"] as? [String: Any],
            let result = command["data"] as? [String: Any],
            let groups = result["groups"] as? [[String: Any]]
        else { return Snapshot() }
        var pair: Pair = [:]
        for group in groups {
            for bucket in group["buckets"] as? [[String: Any]] ?? [] {
                guard bucket["disabled"] as? Bool != true, let id = bucket["id"] as? String,
                    let period = ["gemini-weekly": Period.week, "gemini-5h": .short][id],
                    let fraction = number(bucket["remaining_fraction"]), (0...1).contains(fraction)
                else { continue }
                let reset = (bucket["reset_time"] as? String).flatMap(instant)
                pair[period] = Reading(fraction * 100, reset)
            }
        }
        return Snapshot(pair, .agy, now)
    }

}
