import Foundation

/// `ProcessInfo.thermalState` as the attention rules read it (DA6). `fair` is ordinary warmth and says nothing (SP25).
enum ThermalLevel: Int, Comparable, Sendable {
    case nominal, fair, serious, critical

    init(_ state: ProcessInfo.ThermalState) {
        switch state {
        case .nominal: self = .nominal
        case .fair: self = .fair
        case .serious: self = .serious
        case .critical: self = .critical
        @unknown default: self = .nominal
        }
    }

    static func < (lhs: ThermalLevel, rhs: ThermalLevel) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// A limit window a tool reports, with what is left of it (AG3).
struct AttentionLimit: Equatable, Sendable {
    let tool: AgentTool
    /// `5-hour`, `Weekly`.
    let window: String
    let percentLeft: Double
    /// `14:30`; `nil` when the tool did not say.
    var resets: String?
}

/// How long an app or an agent session has stayed at or above one core without a break, counted while the window is visible
/// (DA8). A hidden window or a gap restarts it, so this never covers time nobody watched.
struct OverCoreStreak: Equatable, Sendable {
    enum Subject: Equatable, Sendable {
        /// An app or background group, by `AppGroup.id`; it opens CPU with its popover.
        case group(String)
        /// An agent session, by `AgentSession.id`; it opens Agents.
        case session(String, AgentTool)
    }

    let subject: Subject
    let name: String
    let seconds: TimeInterval
}

extension OverCoreStreak {
    /// A session's streak belongs to its tool and goes with it when the tool is switched off (AT1); an app's belongs to no tool.
    func isShown(tools: Set<AgentTool>) -> Bool {
        if case .session(_, let tool) = subject { tools.contains(tool) } else { true }
    }
}

/// What the attention rules read: the readings the app already has, plus thermal state, limits and streaks.
struct AttentionInputs: Equatable, Sendable {
    var cpu = Severity.normal
    var memory = Severity.normal
    var disk = Severity.normal
    var thermal = ThermalLevel.nominal
    var limits: [AttentionLimit] = []
    var streaks: [OverCoreStreak] = []
    /// Run-out episodes that have fired and not ended (FU71): a warning for `ActiveWarnings`, never a line here.
    var runOuts: [AttentionRunOut] = []
}

/// Where a line's one button goes (BL7).
enum AttentionAction: Equatable, Sendable {
    case openCPU, openRAM, findSpace, limits
    case openGroup(String), openSession(String)

    var title: String {
        switch self {
        case .openCPU: "Open CPU"
        case .openRAM, .openGroup, .openSession: "Open"
        case .findSpace: "Find space"
        case .limits: "Limits"
        }
    }
}

/// The mark before a line: a thermometer, a reading's severity dot, a tool's logo, or an app's icon.
enum AttentionMark: Equatable, Sendable {
    case hot
    case severity(Severity)
    case tool(AgentTool)
    case group(String)
}

/// One line of `Needs attention`: a mark, the subject, the fact, and one button.
struct AttentionLine: Equatable, Sendable {
    let mark: AttentionMark
    let subject: String
    let fact: String
    /// The fact is bad news in itself (a limit nearly gone), drawn in the change red.
    var factIsAlarm = false
    let action: AttentionAction

    var spoken: String { "\(subject) \(fact)" }
}

/// What needs attention (BL7, SP8, SP25): worst first, at most three lines, each with one action. With nothing to report there
/// are no lines and the block is gone, with no "all fine" line; Overview shows its sentence instead (OV1).
enum AttentionRules {
    static let maximumLines = 3
    /// One core's worth for this long without a break (SP8).
    static let sustained: TimeInterval = 5 * 60
    /// A limit with this much or less left before its reset.
    static let lowLimit = 10.0

    /// Order: a hot Mac first (SP25), then critical readings, then nearly spent limits (fewest left first), then warning
    /// readings, then apps and sessions above one core (longest first).
    static func lines(_ inputs: AttentionInputs) -> [AttentionLine] {
        var hot: [AttentionLine] = []
        if inputs.thermal >= .serious {
            hot.append(AttentionLine(mark: .hot, subject: "Your Mac is hot", fact: "and slowing down", action: .openCPU))
        }
        let readings = [resource(inputs.cpu, subject: "CPU", screen: .cpu, action: .openCPU),
                        resource(inputs.memory, subject: "Memory", screen: .memory, action: .openRAM),
                        resource(inputs.disk, subject: "Startup disk", screen: .storage, action: .findSpace)].compactMap { $0 }
        let critical = readings.filter { $0.mark == .severity(.critical) }
        let warning = readings.filter { $0.mark == .severity(.warning) }
        let limits = inputs.limits.filter { $0.percentLeft <= lowLimit }.sorted { $0.percentLeft < $1.percentLeft }.map(limit)
        let streaks = inputs.streaks.filter { $0.seconds >= sustained }.sorted { $0.seconds > $1.seconds }.map(streak)
        return Array((hot + critical + limits + warning + streaks).prefix(maximumLines))
    }

    private static func resource(_ severity: Severity, subject: String, screen: AppState.Screen, action: AttentionAction) -> AttentionLine? {
        severity == .normal ? nil
            : AttentionLine(mark: .severity(severity), subject: subject, fact: severity.word(for: screen), action: action)
    }

    private static func limit(_ limit: AttentionLimit) -> AttentionLine {
        let left = "\(Int(max(0, limit.percentLeft).rounded()))% left"
        return AttentionLine(mark: .tool(limit.tool), subject: "\(limit.tool.displayName) \(limit.window) limit",
                             fact: [left, limit.resets.map { "resets \($0)" }].compactMap { $0 }.joined(separator: " · "),
                             factIsAlarm: true, action: .limits)
    }

    private static func streak(_ streak: OverCoreStreak) -> AttentionLine {
        let fact = "over one core for \(Int(streak.seconds / 60)) min"
        switch streak.subject {
        case .group(let id): return AttentionLine(mark: .group(id), subject: streak.name, fact: fact, action: .openGroup(id))
        case let .session(id, tool): return AttentionLine(mark: .tool(tool), subject: streak.name, fact: fact, action: .openSession(id))
        }
    }
}
