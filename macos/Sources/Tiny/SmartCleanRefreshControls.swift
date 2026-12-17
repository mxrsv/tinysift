
import SwiftUI

/// The activation `LookButton` has, for Smart Clean controls (`LookActivation`).
typealias SmartCleanRefreshActivation = LookActivation<Int>

/// A row's status (SC-U21, SC-U60): a grey ring while it waits, the system spinner while it is under way, a green check when it is done.
/// The words beside it say the same, so the mark is not read aloud.
struct SmartCleanRefreshStatusMark: View {
    enum Status: Equatable { case waiting, running, done }

    let status: Status

    var body: some View {
        Group {
            switch status {
            case .waiting:
                Circle().strokeBorder(Theme.Look.ink3.opacity(Self.waitingInk), lineWidth: Self.waitingEdge)
                    .frame(width: Self.waitingRing, height: Self.waitingRing)
            case .running:
                SidebarRunningMark()
            case .done:
                Image(systemName: "checkmark.circle.fill").font(.icon(.medium)).symbolRenderingMode(.palette)
                    .foregroundStyle(Color.white, Theme.Look.ok)
            }
        }
        .frame(width: Self.side, height: Self.side)
        .accessibilityHidden(true)
    }

    /// The mock's `.frow` and `.cst`: a 15 pt mark; its grey ring is `#ffffff40` at 1.8 of 24.
    private static let side: CGFloat = 15
    private static let waitingInk = 0.45
    private static let waitingEdge: CGFloat = 1.2
    private static let waitingRing: CGFloat = 11.25
}

extension SmartCleanRefreshRun.Status {
    /// The group's mark in the run's table.
    var mark: SmartCleanRefreshStatusMark.Status {
        switch self {
        case .waiting: .waiting
        case .running: .running
        case .done: .done
        }
    }
}
