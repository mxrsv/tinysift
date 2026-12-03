import Foundation
import TinyEngine

/// One row of the Battery page's app list. Rank and a bar against the leader only: no watts, no percent of battery (R9).
struct BatteryAppRow: Identifiable, Equatable, Sendable {
    /// `.group` carries an `AppGroup.id`, which the row actions and the inspector already take. `.session` carries an
    /// `AgentSession.id`: its row opens Agents, not a group's inspector, because the group is not in `AppState.groups`.
    let id: ResourceRowID
    /// An app's name, or an agent session's repo folder (R6).
    let name: String
    /// `nil` for a session (drawn from `tool`) and for a background process.
    let icon: ItemIconSource?
    /// Set for an agent session.
    let tool: AgentTool?
    /// `#n`, from 1.
    let place: Int
    /// Against the leader of this list, 0 to 1; the bar width.
    let ratio: Double
    /// Percent of one core, for the window's CPU column. `nil` until measured, never zero.
    let cpuPercent: Double?
}

/// What an app list shows, from the energy outcome and the sample it is joined to.
enum BatteryApps: Equatable, Sendable {
    /// `BatteryPage.showsApps` is off.
    case hidden
    /// An energy window exists but the sample it ranks against is not current yet, or nothing was read yet.
    case waiting
    /// Popover only: no earlier open to compare with (`BatteryPage.firstOpenCopy`).
    case firstOpen
    /// Window only: the first `BatteryPage.windowMinimum` seconds after it opened have not passed.
    case collecting
    /// Nothing is above the quiet floor (`BatteryPage.quietCopy`).
    case quiet
    /// The energy counter reports nothing on this Mac (`BatteryPage.unavailableCopy`).
    case unavailable
    case ranked([BatteryAppRow])

    enum Surface: Equatable, Sendable {
        case popover, window

        /// The popover lists three; the window lists every group that spent energy.
        var limit: Int { self == .popover ? PopoverReadings.appRows : .max }
        /// The popover shows applications and agent sessions; the window adds the background processes.
        var includesBackground: Bool { self == .window }
        /// The window has the same floor off, so its Energy, CPU and Name sorts see every group with a measured delta.
        var quietMilliwatts: Double { self == .popover ? ProcessEnergy.quietMilliwatts : 0 }
        /// The list's scope line. The window's span restarts whenever the Battery screen is shown again, because energy is read only
        /// while it is visible (R9), so it names the screen, not the window.
        var scope: String { self == .popover ? "CPU energy since last open" : "CPU energy · since you opened Battery" }
    }

    /// `groups` is `nil` while the sample the groups come from is not current; `sessions` is empty when agents are not read.
    /// Agent sessions are rows of their own, named by their repo, and their processes leave the app that started them.
    /// A process the kernel refused has no delta and is left out of its group, never ranked as zero.
    static func make(_ surface: Surface, outcome: EnergyOutcome?, groups: [AppGroup]?, sessions: [AgentSession],
                     showsApps: Bool = BatteryPage.showsApps) -> BatteryApps {
        guard showsApps else { return .hidden }
        switch outcome {
        case nil: return .waiting
        case .needsBaseline?: return surface == .popover ? .firstOpen : .collecting
        case .unavailable?: return .unavailable
        case .window(let window)?:
            guard let groups else { return .waiting }
            let rows = rows(of: window, surface: surface, groups: groups, sessions: sessions)
            return rows.isEmpty ? .quiet : .ranked(rows)
        }
    }

    private struct Candidate {
        let id: ResourceRowID
        let name: String
        let icon: ItemIconSource?
        let tool: AgentTool?
        let cpuPercent: Double?
        let members: [ProcessIdentity]
    }

    /// The filtering happens before the ranking, so the limit and the leader's scale are of what is shown.
    private static func rows(of window: EnergyWindow, surface: Surface, groups: [AppGroup], sessions: [AgentSession]) -> [BatteryAppRow] {
        let apps = ResourceTable.withoutSessions(groups, sessions: sessions).filter { surface.includesBackground || $0.isApplication }
        let candidates = sessions.map { session in
            Candidate(id: .session(session.id), name: session.label, icon: nil, tool: session.tool, cpuPercent: session.usage.cpuPercent,
                      members: session.members.map(\.identity))
        } + apps.map { group in
            Candidate(id: .group(group.id), name: group.name, icon: group.bundlePath.map { .app(bundlePath: $0) }, tool: nil,
                      cpuPercent: group.cpuPercent, members: group.members.map(\.identity))
        }
        let ranks = window.rank(groups: candidates.enumerated().map { (key: $0.offset, members: $0.element.members) },
                                limit: surface.limit, quietMilliwatts: surface.quietMilliwatts)
        return ranks.map { rank in
            let candidate = candidates[rank.key]
            return BatteryAppRow(id: candidate.id, name: candidate.name, icon: candidate.icon, tool: candidate.tool, place: rank.place,
                                 ratio: rank.ratio, cpuPercent: candidate.cpuPercent)
        }
    }
}
