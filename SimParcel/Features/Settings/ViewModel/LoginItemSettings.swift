import Observation
import ServiceManagement

@MainActor
protocol LoginItemServicing {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginItemServicing {}

@MainActor
@Observable
final class LoginItemSettings {
    private(set) var status: SMAppService.Status
    private(set) var errorMessage: String?
    private let service: any LoginItemServicing

    init(service: any LoginItemServicing = SMAppService.mainApp) {
        self.service = service
        status = service.status
    }

    var isEnabled: Bool {
        status == .enabled || needsApproval
    }

    var needsApproval: Bool {
        status == .requiresApproval
    }

    /// Synchronizes the toggle with changes made in macOS System Settings.
    func refresh() {
        status = service.status
    }

    /// Updates macOS login registration and reports the resulting system status.
    func setEnabled(_ isEnabled: Bool) {
        errorMessage = nil
        do {
            if isEnabled {
                try service.register()
            } else {
                try service.unregister()
            }
        } catch {
            errorMessage = error.localizedDescription
        }

        refresh()
    }
}
