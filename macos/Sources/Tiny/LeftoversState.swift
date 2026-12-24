import Foundation
import Observation
import TinyEngine

/// Whether the Applications sheet has its Leftovers list: on in development and canary builds, where the Develop menu turns it off and
/// on; off in a release until the owner says it is on. Checks set `override`.
enum LeftoversSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.leftovers) }
}

/// What the Leftovers list asks of core. `Engine` conforms; fixtures and checks stand in.
protocol LeftoversEngine: Sendable {
    func uninstallGoneApps(withContainers: Bool, token: CancellationToken) async throws -> FfiGoneApps
}

extension Engine: LeftoversEngine {}

/// The scan for what apps no longer on this Mac left behind. Read-only: it holds no selection and starts no write.
@Observable @MainActor
final class LeftoversState {
    enum Phase: Equatable {
        case idle, scanning, stopped
        /// `containers`: whether other apps' containers were read too.
        case loaded(FfiGoneApps, containers: Bool)
        case failed(String)
    }

    private(set) var phase = Phase.idle
    private(set) var stopping = false

    /// A write on another screen, which holds core's gate alone.
    @ObservationIgnored var writeElsewhere: () -> String? = { nil }
    /// Whether Full Disk Access was seen on. Without it a read of another app's container makes macOS ask, so the scan leaves them out.
    @ObservationIgnored var readsContainers: () -> Bool = { false }
    @ObservationIgnored private let engine: any LeftoversEngine
    /// The sheet closed while the scan ran: its result is dropped.
    @ObservationIgnored private var left = false
    @ObservationIgnored private var token: CancellationToken?

    init(engine: any LeftoversEngine) { self.engine = engine }

    var isScanning: Bool { phase == .scanning }
    var found: FfiGoneApps? { if case .loaded(let found, _) = phase { found } else { nil } }

    /// Why Scan Again is off.
    var scanHeld: String? { isScanning ? LeftoversCopy.scanningTitle : writeElsewhere().map(RunningScan.waitFor) }

    /// The list has nothing yet, or Full Disk Access came after a scan without containers. A stopped or failed scan waits for a press.
    var needsScan: Bool {
        guard scanHeld == nil else { return false }
        return switch phase {
        case .idle: true
        case .loaded(_, let containers): !containers && readsContainers()
        case .scanning, .stopped, .failed: false
        }
    }

    @discardableResult
    func scan() -> Task<Void, Never>? {
        guard scanHeld == nil else { return nil }
        let containers = readsContainers(), token = CancellationToken(), engine = engine
        self.token = token
        stopping = false
        left = false
        phase = .scanning
        return Task {
            do {
                phase = .loaded(try await engine.uninstallGoneApps(withContainers: containers, token: token), containers: containers)
            } catch FfiError.Cancelled {
                phase = .stopped
            } catch {
                phase = .failed(ActionCopy.describe(error))
            }
            self.token = nil
            if left { phase = .idle }
        }
    }

    func stop() {
        guard isScanning else { return }
        stopping = true
        token?.cancel()
    }

    /// The sheet closed. The next one scans again, so an app installed since is never listed as gone.
    func leave() {
        guard isScanning else {
            phase = .idle
            return
        }
        left = true
        stop()
    }
}
