import Darwin
import Foundation

func number(_ value: Any?) -> Double? {
    guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite else {
        return nil
    }
    return n.doubleValue
}

public protocol AgentQuotaProvider: Sendable {
    var service: Service { get }
    var installed: Bool { get }
    var method: String { get }
    func method(in language: UILanguage) -> String
    func read(allowCLI: Bool) -> Snapshot
    func poll(allowCLI: Bool, manual: Bool) -> PollResult
}

extension AgentQuotaProvider {
    public func poll(allowCLI: Bool, manual: Bool) -> PollResult {
        PollResult(read(allowCLI: allowCLI), .localOnly)
    }
    public func method(in language: UILanguage) -> String { method }
}

public struct AgentRegistry {
    public let providers: [Service: any AgentQuotaProvider]
    public init(_ plugins: [any AgentQuotaProvider] = Service.allCases.map { LocalProvider($0) }) {
        providers = Dictionary(uniqueKeysWithValues: plugins.map { ($0.service, $0) })
    }
}

public struct LocalProvider: AgentQuotaProvider {
    public let service: Service
    private let home: URL
    private let roots: [String]
    private let apps: [String]
    public init(
        _ service: Service, home: URL = FileManager.default.homeDirectoryForCurrentUser,
        roots: [String]? = nil, apps: [String]? = nil
    ) {
        self.service = service
        self.home = home
        self.roots =
            roots ?? [
                home.path + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin",
                home.path + "/.opencode/bin", home.path + "/.bun/bin", home.path + "/.npm-global/bin",
                home.path + "/.volta/bin", "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin",
            ]
        self.apps = apps ?? ["/Applications", home.path + "/Applications"]
    }
    private func binary(_ name: String) -> String? {
        roots.map { $0 + "/" + name }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }
    private var probe: (String, [String]) {
        switch service {
        case .codex: return ("codex", ["Codex"])
        case .antigravity: return ("agy", ["Antigravity", "Antigravity IDE"])
        case .claude: return ("claude", [])
        case .cursor: return ("cursor-agent", ["Cursor"])
        case .copilot: return ("copilot", ["GitHub Copilot", "GitHub Copilot for Xcode"])
        case .gemini: return ("gemini", [])
        case .opencode: return ("opencode", ["OpenCode"])
        }
    }
    public var installed: Bool {
        if binary(probe.0) != nil || (service == .cursor && binary("cursor") != nil) { return true }
        if service == .copilot {
            let dir = home.appendingPathComponent(".vscode/extensions")
            if (try? FileManager.default.contentsOfDirectory(atPath: dir.path))?.contains(where: {
                $0.hasPrefix("github.copilot-")
            }) == true {
                return true
            }
        }
        let nodeVersions = home.appendingPathComponent(".nvm/versions/node")
        if let versions = try? FileManager.default.contentsOfDirectory(
            at: nodeVersions, includingPropertiesForKeys: nil),
            versions.contains(where: {
                FileManager.default.isExecutableFile(atPath: $0.appendingPathComponent("bin/" + probe.0).path)
            })
        {
            return true
        }
        return apps.contains { path in
            probe.1.contains { FileManager.default.fileExists(atPath: path + "/" + $0 + ".app") }
        }
    }
    public var method: String { LanguagePreference.system.resolve().method(service) }
    public func method(in language: UILanguage) -> String { language.method(service) }

    public func read(allowCLI: Bool) -> Snapshot {
        poll(allowCLI: allowCLI, manual: false).snapshot
    }

    public func poll(allowCLI: Bool, manual: Bool) -> PollResult {
        let history = localHistory()
        let session = service == .codex
            ? CodexProvider(root: home.appendingPathComponent(".codex/sessions")).read() : Snapshot()
        return Self.select(service, history: history, session: session, allowCLI: allowCLI, manual: manual) {
            switch service {
            case .codex:
                guard let path = binary("codex") else { return nil }
                return Command.run(path, ["app-server"], rpc: true).flatMap { CodexProvider.rpc($0) } ?? Snapshot()
            case .antigravity:
                guard let path = binary("agy") else { return nil }
                return Command.run(path, ["usage", "--json"]).map { AntigravityProvider.decode($0) } ?? Snapshot()
            case .copilot:
                guard let path = binary("gh") else { return nil }
                return Command.run(path, ["api", "--hostname", "github.com", "/copilot_internal/user"])
                    .flatMap { Self.copilot($0) } ?? Snapshot()
            default: return nil
            }
        }
    }

    // nil means no executable. An empty reply after an attempt must trigger
    // backoff even if a usable older snapshot is available for display.
    static func select(
        _ service: Service, history: Snapshot, session: Snapshot = Snapshot(),
        allowCLI: Bool, manual: Bool, now: Date = Date(), command: () -> Snapshot?
    ) -> PollResult {
        func valid(_ snapshot: Snapshot) -> Bool {
            !snapshot.displayedPeriods(for: service, calibration: Calibration(), at: now).isEmpty
        }
        // Keep each sample intact. Never merge windows across different sources.
        let local = [history, session].filter(valid).max { $0.observed < $1.observed } ?? Snapshot()
        if !allowCLI || Task.isCancelled || (!manual && now.timeIntervalSince(local.observed) < PollSchedule.interval) {
            return PollResult(local, .localOnly)
        }
        guard let remote = command() else { return PollResult(local, .localOnly) }
        return valid(remote) ? PollResult(remote, .succeeded) : PollResult(local, .failed)
    }

    private func localHistory() -> Snapshot {
        let url = home.appendingPathComponent("Library/Application Support/Orca/orca-usage-readings.json")
        guard
            let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
            info.isRegularFile == true, info.isSymbolicLink == false, (info.fileSize ?? Int.max) < 4_194_304,
            let data = try? Data(contentsOf: url)
        else { return Snapshot() }
        return OrcaHistory.decode(data, for: service)
    }

    static func copilot(_ data: Data, now: Date = Date()) -> Snapshot? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let buckets = json["quota_snapshots"] as? [String: [String: Any]]
        else { return nil }
        let reset = (json["quota_reset_date_utc"] as? String ?? json["quota_reset_date"] as? String)
            .flatMap { instant($0) ?? instant($0 + "T00:00:00Z") }
        var values: Pair = [:]
        for (key, period) in [
            "premium_interactions": Period.credits, "chat": .chat, "completions": .completion,
        ] {
            guard let b = buckets[key], b["unlimited"] as? Bool != true else { continue }
            var pct = number(b["percent_remaining"])
            if pct == nil, let n = number(b["remaining"]), let total = number(b["entitlement"]), total > 0 {
                pct = n * 100 / total
            }
            if let pct, (0...100).contains(pct) { values[period] = Reading(pct, reset) }
        }
        return values.isEmpty ? nil : Snapshot(values, .github, now)
    }
}

extension CodexProvider {
    static func rpc(_ data: Data, now: Date = Date()) -> Snapshot? {
        guard let reply = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let result = reply["result"] as? [String: Any],
            let limits = (result["rateLimitsByLimitId"] as? [String: [String: Any]])?["codex"] ?? result[
                "rateLimits"] as? [String: Any],
            (limits["limitId"] as? String ?? "codex") == "codex"
        else { return nil }
        var values: Pair = [:]
        for key in ["primary", "secondary"] {
            guard let entry = limits[key] as? [String: Any],
                let minutes = entry["windowDurationMins"] as? Int,
                let period = [300: Period.short, 10080: .week][minutes],
                let used = number(entry["usedPercent"]), (0...100).contains(used)
            else { continue }
            let seconds = number(entry["resetsAt"])
            if let seconds, !(0..<253_402_300_800).contains(seconds) { continue }
            values[period] = Reading(100 - used, seconds.map(Date.init(timeIntervalSince1970:)))
        }
        return values.isEmpty ? nil : Snapshot(values, .rpc, now)
    }
}

// Only fixed commands, no shell. Keep replies in memory, suppress diagnostics and bound the wait.
private enum Command {
    static func run(_ path: String, _ args: [String], rpc: Bool = false) -> Data? {
        let process = Process()
        let output = Pipe()
        let input = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        process.standardInput = rpc ? input : FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        var env = ProcessInfo.processInfo.environment
        env["PATH"] =
            "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:"
            + FileManager.default.homeDirectoryForCurrentUser.path + "/.local/bin"
        env["GH_PROMPT_DISABLED"] = "1"
        env["AGY_CLI_DISABLE_AUTO_UPDATE"] = "true"
        process.environment = env
        guard !Task.isCancelled else { return nil }
        do { try process.run() } catch { return nil }
        defer {
            try? input.fileHandleForWriting.close()
            if process.isRunning {
                process.terminate()
                for _ in 0..<10 where process.isRunning { Thread.sleep(forTimeInterval: 0.02) }
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
        }
        let fd = output.fileHandleForReading.fileDescriptor
        guard fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else { return nil }
        var pending = 1
        if rpc {
            guard !Task.isCancelled else { return nil }
            let writer = input.fileHandleForWriting
            _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
            let initLine =
                #"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"AgentQuotaWidget","version":"2.0"}}}"#
            do { try writer.write(contentsOf: Data((initLine + "\n").utf8)) } catch { return nil }
        }
        var bytes = [UInt8](repeating: 0, count: 8192)
        var data = Data()
        let end = ProcessInfo.processInfo.systemUptime + 16
        while !Task.isCancelled && ProcessInfo.processInfo.systemUptime < end && data.count < 524288 {
            let n = Darwin.read(fd, &bytes, 8192)
            if n > 0 {
                data.append(contentsOf: bytes.prefix(n))
                if rpc {
                    while let newline = data.firstIndex(of: 10) {
                        let line = data[..<newline]
                        data = data[data.index(after: newline)...]
                        guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                            obj["id"] as? Int == pending
                        else { continue }
                        if pending == 2 { return line }
                        guard !Task.isCancelled, obj["result"] != nil else { return nil }
                        pending = 2
                        let request =
                            #"{"method":"initialized"}"# + "\n"
                            + #"{"id":2,"method":"account/rateLimits/read","params":{}}"# + "\n"
                        do { try input.fileHandleForWriting.write(contentsOf: Data(request.utf8)) } catch {
                            return nil
                        }
                    }
                }
                continue
            }
            if n == 0 && !process.isRunning { return !rpc && process.terminationStatus == 0 ? data : nil }
            if n < 0 && errno != EAGAIN && errno != EINTR { break }
            Thread.sleep(forTimeInterval: 0.025)
        }
        return nil
    }
}
