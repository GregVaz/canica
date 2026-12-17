import Observation
import ServiceManagement

enum LoginItemStatus: Equatable {
    case enabled, notRegistered
    /// Registered, but the user has to allow it in System Settings.
    case requiresApproval
    case notFound
}

@MainActor protocol LoginItemService: AnyObject {
    var status: LoginItemStatus { get }
    func register() throws
    func unregister() throws
}

/// The login item of the app, through `SMAppService`.
@MainActor final class SystemLoginItem: LoginItemService {
    private let service = SMAppService.mainApp

    var status: LoginItemStatus {
        switch service.status {
        case .enabled: .enabled
        case .requiresApproval: .requiresApproval
        case .notRegistered: .notRegistered
        case .notFound: .notFound
        @unknown default: .notRegistered
        }
    }

    func register() throws { try service.register() }
    func unregister() throws { try service.unregister() }
}

@MainActor @Observable final class LoginItemModel {
    enum Problem: Equatable {
        case needsApproval
        case failed(reason: String)
    }

    private(set) var isOn = false
    private(set) var problem: Problem?

    @ObservationIgnored private let service: any LoginItemService
    @ObservationIgnored private var failure: String?
    /// What the last `setOn` asked for. A failure is only current while the status still differs.
    @ObservationIgnored private var requested: Bool?

    init(service: any LoginItemService) {
        self.service = service
        refresh()
    }

    /// Reads the status again: the user can change it in System Settings at any time.
    func refresh() {
        let status = service.status
        isOn = status == .enabled || status == .requiresApproval
        if failure != nil, isOn == requested { failure = nil }
        if status == .requiresApproval {
            problem = .needsApproval
        } else if let failure {
            problem = .failed(reason: failure)
        } else {
            problem = nil
        }
    }

    func setOn(_ on: Bool) {
        failure = nil
        requested = on
        do {
            if on { try service.register() } else { try service.unregister() }
        } catch {
            failure = error.localizedDescription
        }
        refresh()
    }
}
