import Foundation
import Observation

/// The facts the stats pages by role keep beyond the process sample (DA5-DA9), in one place
/// so `AppState` holds one property for them. Each is filled by `AppStateStatsFacts` and only while its region is on (AC-S11); with
/// every region off this holds empty values, no observer and no task.
@MainActor @Observable
final class StatsFacts {
    /// Thermal state (DA6); observing starts with Overview.
    let thermal = ThermalState()
    /// The reading history of the tools' limits (DA4), read on its own interval while the Agents region is on.
    let limits = LimitHistoryRecorder()
    /// Maximum capacity and cycles (DA5); `nil` until read, on a Mac without a battery, or when unreadable.
    private(set) var batteryHealth: BatteryHealth?
    /// Time at or above one core per group and session (DA8).
    private(set) var overCore = OverCoreStreaks()
    /// Sessions that ended during this run (DA9).
    private(set) var ended = EndedSessions()
    /// How long each live session has been idle, as the window saw it (AG5).
    private(set) var idle = AgentIdleTracker()
    /// The session the Agents page's warning card is for, held a minute after its streak breaks (AG4).
    private(set) var warningCard = AgentWarningCardHold()
    @ObservationIgnored var limitsTask: Task<Void, Never>?

    func setBatteryHealth(_ health: BatteryHealth?) { if health != batteryHealth { batteryHealth = health } }

    func observeOverCore(_ readings: [OverCoreStreaks.Reading], at date: Date) { overCore.observe(readings, at: date) }
    /// A hidden window restarts every streak (DA8).
    func windowHidden() { overCore.restart() }

    func observeIdle(_ sessions: [AgentSession], at date: Date) { idle.observe(sessions, at: date) }

    func observeWarningCard(at date: Date) { warningCard.observe(overCore.streaks, at: date) }

    func observeEnded(_ sessions: [AgentSession], at date: Date, tools: Set<AgentTool> = AgentTool.all) {
        ended.observe(sessions, at: date, tools: tools, cost: \.cpuSeconds)
    }
}
