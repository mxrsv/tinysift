import Observation
import ServiceManagement

/// The part of `SMAppService` the toggle uses; a fake in checks.
protocol LoginItem {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginItem {}

/// Open at login, offered and never assumed: it starts off and only the user turns it on. The switch shows what the system
/// reports, not what was last asked, because the user can change it in System Settings.
@MainActor @Observable
final class LaunchAtLogin {
    private(set) var status: SMAppService.Status
    /// Why the last change failed, in words for the user; nil after a change that worked.
    private(set) var failure: String?
    @ObservationIgnored private let item: any LoginItem

    init(item: any LoginItem = SMAppService.mainApp) {
        self.item = item
        status = item.status
    }

    var isOn: Bool { status == .enabled }
    /// The system holds the item until the user approves it in System Settings > General > Login Items.
    var needsApproval: Bool { status == .requiresApproval }

    func set(_ on: Bool) {
        do {
            if on { try item.register() } else { try item.unregister() }
            failure = nil
        } catch {
            failure = "Open at login did not change: \(error.localizedDescription)"
        }
        refresh()
    }

    /// Reads the system again, for when the window or Settings shows.
    func refresh() { status = item.status }
}
