import Foundation
import Observation

/// `ProcessInfo.thermalState`, kept current by its change notification (DA6). It is read
/// once when `start()` is called and then only when the system says it changed: no timer. Until started it reads `nominal`, which the
/// attention rules treat as saying nothing. Started only while a region that shows it is on (AC-S11).
@MainActor @Observable
final class ThermalState {
    private(set) var level = ThermalLevel.nominal
    @ObservationIgnored private let read: () -> ProcessInfo.ThermalState
    @ObservationIgnored private let center: NotificationCenter
    @ObservationIgnored private var observer: (any NSObjectProtocol)?

    /// `read` and `center` replace the process's own for a check.
    init(read: @escaping () -> ProcessInfo.ThermalState = { ProcessInfo.processInfo.thermalState }, center: NotificationCenter = .default) {
        self.read = read
        self.center = center
    }

    isolated deinit { stop() }

    var isObserving: Bool { observer != nil }

    func start() {
        guard observer == nil else { return }
        level = ThermalLevel(read())
        observer = center.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.level = ThermalLevel(self?.read() ?? .nominal) }
        }
    }

    func stop() {
        observer.map(center.removeObserver)
        observer = nil
    }
}
