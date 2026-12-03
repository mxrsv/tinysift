import SwiftUI

// The two blocks Smart Clean's new page draws in more than one state and the new look does not have (
// SC-U01, plan task 10): the page's large button (the hero's Start Scan and Stop, the band's Clean, the run's Stop, Done's Scan Again and
// Clean) and the status mark of a family while scanning and of a group while cleaning (Waiting, a spinner, Done). One copy of each.
//
// Public API
//   SmartCleanRefreshButton          one filled or quiet button in one of the page's sizes; dimmed and inert while it cannot act
//   SmartCleanRefreshButton.Size     start (208 × 45), heroStop (144 × 32), band (40 high), run (35 high), runStop (96 × 35)
//   SmartCleanRefreshStatusMark      a grey ring, the system spinner or a green check, at the mock's 15 pt

/// The page's large button (the mock's `.go`, `.go2`, `.cta`, `.go3`): filled in the action blue with a lit top edge, or quiet on the
/// raised fill with an edge; a capsule in every size. While it cannot act it is the quiet fill with dimmed words, and takes no click,
/// no keys and no hand. The new look's `LookButton` is a 26 pt control, so the page keeps this one for its own actions.
struct SmartCleanRefreshButton: View {
    enum Kind { case filled, quiet }

    /// A size from the mock, with its type step. `width` fixes the button's width; without one it hugs its words with `inset` each side.
    struct Size: Equatable {
        let width: CGFloat?
        let height: CGFloat
        let step: TypeScale.Step
        let inset: CGFloat
        /// The hero's Start Scan glows under (the mock's `.go`).
        var glows = false

        /// Idle's Start Scan (SC-U10).
        static let start = Self(width: 208, height: 45, step: .title, inset: Theme.Space.s5, glows: true)
        /// The scanning hero's Stop (SC-U20).
        static let heroStop = Self(width: 144, height: 32, step: .label, inset: Theme.Space.s4)
        /// Results' `Clean <figure>`, the page's one action (SC-U30).
        static let band = Self(width: nil, height: 40, step: .heading, inset: Theme.Space.s5)
        /// Done's Scan Again and Clean (SC-U70).
        static let run = Self(width: nil, height: 35, step: .lead, inset: Theme.Space.s4)
        /// The run's Stop where Clean was (SC-U60).
        static let runStop = Self(width: 96, height: 35, step: .lead, inset: Theme.Space.s4)
    }

    let title: String
    var symbol: String?
    var kind = Kind.filled
    var size = Size.band
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    /// Look v2 controls (mock match, 2026-11-22; mock diff S6): a capsule (mock `.nc`, `.npri`).
    static let radius: CGFloat = Theme.Radius.pill
    /// The inner top light of the filled button and of the band's tile (the mock's `inset 0 1px 0 #ffffff38`).
    static let highlight = 0.18
    static var innerLight: LinearGradient {
        LinearGradient(colors: [Color.white.opacity(highlight), .clear], startPoint: .top, endPoint: .center)
    }

    /// The Start Scan glow (`0 8px 22px -8px #0a7cfdaa`).
    private static let glowOpacity = 0.45
    private static let glowRadius: CGFloat = 7
    private static let glowDrop: CGFloat = 8

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.radius)
        let filled = kind == .filled && enabled
        HStack(spacing: Theme.Space.s2) {
            if let symbol { Image(systemName: symbol).font(.icon(.small, weight: .semibold)) }
            Text(title).monospacedDigit().lineLimit(1)
        }
        .font(.scaled(size.step, weight: .semibold))
        .foregroundStyle(!enabled ? Theme.Look.ink3 : filled ? Color.white : Theme.Look.ink)
        .padding(.horizontal, size.width == nil ? size.inset : 0)
        .frame(width: size.width, height: size.height)
        .background {
            if filled {
                let blue = Color.clear.lookSurface(.primary(.deep), in: shape)
                if size.glows {
                    blue.shadow(color: Theme.Look.action.opacity(Self.glowOpacity), radius: Self.glowRadius, y: Self.glowDrop)
                } else {
                    blue
                }
                shape.strokeBorder(Self.innerLight)
            } else {
                // A filled button that cannot act loses its edge with its blue (the mock's `.cta[disabled]`); a quiet one keeps it.
                Color.clear.lookSurface(kind == .quiet ? .control : .control(.flat), in: shape)
            }
        }
        .fixedSize()
        .modifier(SmartCleanRefreshActivation(enabled: enabled, cornerRadius: Self.radius, action: action))
        .accessibilityElement(children: .ignore).accessibilityLabel(title).accessibilityAddTraits(.isButton)
    }
}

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

extension SmartCleanFamilyRow.State {
    /// The family's mark under `Currently checking`.
    var mark: SmartCleanRefreshStatusMark.Status {
        switch self {
        case .waiting: .waiting
        case .checking: .running
        case .complete: .done
        }
    }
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
