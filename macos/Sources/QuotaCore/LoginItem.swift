import ServiceManagement

public struct LoginItem {
    public enum Failure: Error { case approvalNeeded, statusMismatch }
    private let status: () -> SMAppService.Status
    private let register: () throws -> Void
    private let unregister: () throws -> Void

    public init() {
        self.init(
            status: { SMAppService.mainApp.status },
            register: { try SMAppService.mainApp.register() },
            unregister: { try SMAppService.mainApp.unregister() })
    }

    init(
        status: @escaping () -> SMAppService.Status,
        register: @escaping () throws -> Void, unregister: @escaping () throws -> Void
    ) {
        self.status = status
        self.register = register
        self.unregister = unregister
    }

    public var enabled: Bool { status() == .enabled }
    public var description: String {
        switch status() {
        case .enabled: return "enabled"
        case .notRegistered: return "notRegistered"
        case .requiresApproval: return "requiresApproval"
        case .notFound: return "notFound"
        @unknown default: return "unknown"
        }
    }

    public func setEnabled(_ requested: Bool) throws {
        guard enabled != requested else { return }
        if requested {
            if status() == .requiresApproval { throw Failure.approvalNeeded }
            try register()
            if status() == .requiresApproval { throw Failure.approvalNeeded }
        } else {
            try unregister()
        }
        guard enabled == requested else { throw Failure.statusMismatch }
    }
}
