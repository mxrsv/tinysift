import Foundation

/// The development switch for the one alert count (UG-P2, UG-PO3, FU69; plan task 03): on
/// in development builds until the popover's cut-over removes it, so `main` stays releasable. Off, every surface keeps today's marks:
/// Overview's sidebar row carries nothing and the popover's rail reads `PopoverReadings.severity(_:)`.
enum AlertCountSwitch {
    /// On in every build since 2026-11-26: the owner turned every development switch on for release.
    static let built = true
}

/// A run-out episode that has fired and not ended (UG-A3, FU71). The run-out rule starts and ends an episode; this only names its window.
struct AttentionRunOut: Equatable, Sendable {
    let tool: AgentTool
    /// `5-hour`, `Weekly`.
    let window: String
}

/// One active warning (FU69): one per condition, never a mark per surface.
struct ActiveWarning: Equatable, Sendable {
    enum Condition: Equatable, Sendable {
        case cpu, thermal, memory, disk
        case lowLimit(AgentTool, window: String)
        case runOut(AgentTool, window: String)
    }

    let condition: Condition
    /// `.warning` or `.critical`; a normal reading is no warning.
    let severity: Severity

    /// The page the warning belongs to: thermal is CPU's, a limit and a run-out episode are Agents'.
    var page: PopoverPage {
        switch condition {
        case .cpu, .thermal: .cpu
        case .memory: .ram
        case .disk: .disk
        case .lowLimit, .runOut: .agents
        }
    }
}

/// The active warnings (UG-P2, UG-PO3, UG-PO10, FU69, FU71): the one list Overview's sidebar badge, the popover's page marks and its
/// `N alerts` read, so every surface shows the same number for the same inputs. Listed in the popover's tab order (CPU, RAM, Agents,
/// Disk), so the most severe warning's page is the leftmost of the worst.
struct ActiveWarnings: Equatable, Sendable {
    let all: [ActiveWarning]

    /// `locked` hides agent limits and run-out episodes when set.
    init(_ inputs: AttentionInputs, locked: Bool = false) {
        let readings: [ActiveWarning] = [
            Self.reading(.cpu, inputs.cpu), Self.reading(.thermal, Self.severity(of: inputs.thermal)),
            Self.reading(.memory, inputs.memory),
        ].compactMap { $0 }
        let limits = locked ? [] : inputs.limits.filter { $0.percentLeft <= AttentionRules.lowLimit }
            .sorted { $0.percentLeft < $1.percentLeft }
            .map { ActiveWarning(condition: .lowLimit($0.tool, window: $0.window), severity: Self.severity(of: $0)) }
        let runOuts = locked ? [] : inputs.runOuts.map { ActiveWarning(condition: .runOut($0.tool, window: $0.window), severity: .warning) }
        all = readings + limits + runOuts + [Self.reading(.disk, inputs.disk)].compactMap { $0 }
    }

    var count: Int { all.count }

    /// The most severe warning's severity: the colour of the badge's dot. `nil` with nothing active.
    var worst: Severity? { all.map(\.severity).max() }

    /// The page of the most severe warning, where `N alerts` and the badge lead (UG-PO10).
    var target: PopoverPage? { worst.flatMap { worst in all.first { $0.severity == worst }?.page } }

    /// A page's mark: its most severe warning, normal when it has none (UG-PO3).
    func severity(of page: PopoverPage) -> Severity { all.filter { $0.page == page }.map(\.severity).max() ?? .normal }

    private static func reading(_ condition: ActiveWarning.Condition, _ severity: Severity) -> ActiveWarning? {
        severity == .normal ? nil : ActiveWarning(condition: condition, severity: severity)
    }

    /// A Mac that is `serious` warns and one that is `critical` is critical; `fair` is ordinary warmth and says nothing (SP25).
    static func severity(of thermal: ThermalLevel) -> Severity {
        switch thermal {
        case .nominal, .fair: .normal
        case .serious: .warning
        case .critical: .critical
        }
    }

    /// At 10% left or less a limit warns; at the 0% its figure shows, it is spent and critical (UG-PO3, `[I 5]`).
    private static func severity(of limit: AttentionLimit) -> Severity {
        Int(max(0, limit.percentLeft).rounded()) == 0 ? .critical : .warning
    }
}
