import Foundation
import TinyEngine

/// The development switch for Alerts (UG-A1, UG-A4–UG-A7; plan task 01): on in development
/// builds until the owner approves it by eye and the release removes the switch (W17). With it off there is no Alerts section, no
/// Notifications row, no notification centre, and the background reads start only for the regions on screen, as before.
enum AlertsSwitch {
    /// On in every build since 2026-11-26: the owner turned every development switch on for release.
    static let built = true
}

/// One row of Settings › Alerts (AL1, without "App or session above one core", FU30). Declaration order is the page's order; a new alert is a new case here.
/// `lowSpace` has no row there: picking it in Settings › Clean is what turns its notice on (`rows`).
enum AlertKind: String, CaseIterable, Sendable {
    case diskFull, limitLow, cpuMaxed, memoryCritical, hot, limitRunOut, scheduledScan, lowSpace

    /// Settings › Alerts' rows.
    static var rows: [AlertKind] { allCases.filter { $0 != .lowSpace } }

    var title: String {
        switch self {
        case .diskFull: "Startup disk almost full"
        case .limitLow: "Agent limit running low"
        case .cpuMaxed: "CPU maxed out for 5 minutes"
        case .memoryCritical: "Memory pressure critical"
        case .hot: "Mac is hot and slowing down"
        case .limitRunOut: "Agent limit runs out before reset"
        case .scheduledScan: "Scheduled scan found space"
        case .lowSpace: LowSpaceCopy.title
        }
    }

    /// `Notify` before the user changes it (AL1, SW3).
    var notifiesByDefault: Bool {
        switch self {
        case .diskFull, .limitLow, .limitRunOut, .scheduledScan, .lowSpace: true
        case .cpuMaxed, .memoryCritical, .hot: false
        }
    }

    /// The number `Alert at` sets; `nil` for an alert without one.
    var level: AlertLevel? {
        switch self {
        case .diskFull: AlertLevel(range: 86...99, standard: 95, unit: "% used")
        case .limitLow: AlertLevel(range: 1...50, standard: 10, unit: "% left")
        case .cpuMaxed: AlertLevel(range: 71...99, standard: 90, unit: "%")
        case .scheduledScan: AlertLevel(range: 1...100, standard: 5, unit: " GB")
        case .memoryCritical, .hot, .limitRunOut, .lowSpace: nil
        }
    }

    /// Where a click on its notification opens the window (AL1, AL4).
    var page: AlertPage {
        switch self {
        case .diskFull, .scheduledScan, .lowSpace: .smartClean
        case .limitLow, .limitRunOut: .agents
        case .cpuMaxed, .hot: .cpu
        case .memoryCritical: .ram
        }
    }

    /// How long the reading stays at its level before the notification goes out (AL3: CPU after 5 minutes).
    var holds: TimeInterval { self == .cpuMaxed ? AlertEpisodes.cpuHold : 0 }
}

/// A page a notification opens. Smart Clean is its own case because the app reaches it through `openCleanReview`.
enum AlertPage: Equatable, Sendable {
    case smartClean, agents, cpu, ram
}

/// `Alert at`: a whole number in a range, with the words after it ("95% used").
struct AlertLevel: Equatable, Sendable {
    let range: ClosedRange<Int>
    let standard: Int
    let unit: String

    func clamped(_ value: Int) -> Int { min(max(value, range.lowerBound), range.upperBound) }
    func text(_ value: Int) -> String { "\(value)\(unit)" }
}

/// What macOS says about TinySift's notifications (AL7): never asked, allowed, or turned off in System Settings.
enum NotificationPermission: Equatable, Sendable {
    case notAsked, allowed, turnedOff

    var label: String {
        switch self {
        case .notAsked: "Not asked yet"
        case .allowed: "Allowed"
        case .turnedOff: "Turned off"
        }
    }
}

/// One notification: the alert's name as the title and the fact with its figure as the body (AL4). `id` names the episode's subject,
/// so a later notice about the same subject replaces the earlier one in Notification Centre.
struct AlertNotice: Equatable, Sendable {
    let id: String
    let kind: AlertKind
    let title: String
    let body: String
    /// The same alert as a toast under the menu bar item (spec menubar-toasts), built from the same readings.
    var toast: MenuBarToast?
    /// A step up to critical within an episode that already fired (T13): it toasts once more and posts no second notification.
    var stepUp = false
}

/// The readings the alert rules look at, from the record that runs while the app does (AL6) and the limits history.
struct AlertReadings: Equatable, Sendable {
    struct Limit: Equatable, Sendable {
        let tool: AgentTool
        let minutes: Int
        let usedPercent: Double
        let resetsAt: Date
        /// What the run-out rule says of this window now (UG-A3), not the on-screen forecast.
        var forecast = RunOutForecast.unknown
    }

    /// Whole-machine CPU in percent of all cores; `nil` while warming up or unread.
    var cpu: Double?
    var memoryPressure: FfiMemoryPressure?
    var memoryUsed: UInt64?
    var memoryTotal: UInt64?
    var diskUsed: UInt64?
    var diskTotal: UInt64?
    var thermal = ThermalLevel.nominal
    /// The newest reading of each limit window of the tools that are on (AL8).
    var limits: [Limit] = []
}

/// The words of each notification (AL4). Figures are formatted the way the window formats them.
enum AlertCopy {
    static func notice(_ kind: AlertKind, subject: String, readings: AlertReadings, limit: AlertReadings.Limit? = nil,
                       at now: Date = Date(), stepUp: Bool = false) -> AlertNotice {
        let id = subject.isEmpty ? kind.rawValue : "\(kind.rawValue).\(subject)"
        return AlertNotice(id: id, kind: kind, title: kind.title, body: body(kind, readings: readings, limit: limit, at: now),
                           toast: MenuBarToastCopy.toast((id, kind), readings: readings, limit: limit, at: now), stepUp: stepUp)
    }

    private static func body(_ kind: AlertKind, readings: AlertReadings, limit: AlertReadings.Limit?, at now: Date) -> String {
        switch kind {
        case .diskFull:
            guard let used = readings.diskUsed, let total = readings.diskTotal, total > 0 else { return kind.title }
            return "\(percent(Double(used) / Double(total) * 100))% used, \(ResourceFormat.bytes(Double(total - used))) free"
        case .limitLow:
            guard let limit else { return kind.title }
            let resets = limit.resetsAt.formatted(date: .omitted, time: .shortened)
            return "\(limit.tool.displayName) \(AgentLimitWindow.label(minutes: limit.minutes)): \(percent(100 - limit.usedPercent))% left, resets \(resets)"
        case .cpuMaxed:
            return "\(percent(readings.cpu ?? 0))% of all cores for 5 minutes"
        case .memoryCritical:
            guard let used = readings.memoryUsed, let total = readings.memoryTotal else { return "Memory pressure is critical" }
            return "Memory pressure is critical, \(ResourceFormat.bytes(Double(used))) of \(ResourceFormat.bytes(Double(total))) used"
        case .hot:
            return "macOS is slowing your Mac down to cool it"
        case .scheduledScan, .lowSpace:
            return kind.title
        case .limitRunOut:
            // UG-A2. Times as the window's forecast writes them (`Out ~… · resets …`): a weekday when it is not today.
            guard let limit, case .runsOut(let runOut) = limit.forecast else { return kind.title }
            let window = "\(limit.tool.displayName) \(AgentLimitWindow.label(minutes: limit.minutes))"
            return "\(window) runs out ~\(OverviewLimit.clock(runOut.runsOutAt, now: now)), resets \(OverviewLimit.clock(runOut.resetsAt, now: now))"
        }
    }

    /// The scan alert's body (AL4): what the scan found, with its bound, and that nothing was removed.
    static func scanNotice(bytes: UInt64, isLowerBound: Bool) -> AlertNotice {
        let kind = AlertKind.scheduledScan
        return AlertNotice(id: kind.rawValue, kind: kind, title: kind.title,
                           body: "Found \(isLowerBound ? "at least " : "")\(CleanCopy.bytes(bytes)) you can clean. Nothing was removed.",
                           toast: MenuBarToastCopy.scanToast(id: kind.rawValue, bytes: bytes, isLowerBound: isLowerBound))
    }

    /// `words` are `ScheduledCleanCopy`'s.
    static func scheduledCleanNotice(_ words: String) -> AlertNotice {
        let kind = AlertKind.scheduledScan
        return AlertNotice(id: "\(kind.rawValue).clean", kind: kind, title: ScheduledCleanCopy.title, body: words,
                           toast: MenuBarToast(id: "\(kind.rawValue).clean", kind: kind, icon: .broom, severity: nil, title: ScheduledCleanCopy.title,
                                               before: words, figure: "", after: "", spokenLine: words))
    }

    /// `When space runs low`: one ID, so a later notice replaces the one before it and a click always speaks of the last.
    static func lowSpaceNotice(_ notice: LowSpaceNotice) -> AlertNotice {
        let kind = AlertKind.lowSpace
        return AlertNotice(id: kind.rawValue, kind: kind, title: notice.title, body: notice.body,
                           toast: MenuBarToast(id: kind.rawValue, kind: kind, icon: .broom, severity: nil, title: notice.title,
                                               before: notice.fact, figure: "", after: "", spokenLine: notice.fact))
    }

    private static func percent(_ value: Double) -> Int { Int(max(0, value).rounded()) }
}
