import Foundation
import Observation
import TinyEngine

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
    /// What was seen running in agent sessions, and what the processes they left run (`AppStateLeftBehind`).
    private(set) var left = LeftBehindTracker()
    private(set) var leftTasks: [ProcessIdentity: FfiProcessTask] = [:]
    @ObservationIgnored var leftRead: Task<Void, Never>?
    @ObservationIgnored private var lastLeftRead: Date?
    @ObservationIgnored var limitsTask: Task<Void, Never>?

    func setBatteryHealth(_ health: BatteryHealth?) { if health != batteryHealth { batteryHealth = health } }

    func observeOverCore(_ readings: [OverCoreStreaks.Reading], at date: Date) { overCore.observe(readings, at: date) }
    /// A hidden window restarts every streak (DA8).
    func windowHidden() { overCore.restart() }

    func observeLeft(_ sessions: [AgentSession], rows: [FfiProcessInfo], at date: Date, tools: Set<AgentTool>) {
        left.observe(sessions, rows: rows, at: date, tools: tools)
    }
    func keepLeftTasks(_ tasks: [ProcessIdentity: FfiProcessTask]) { if tasks != leftTasks { leftTasks = tasks } }
    func forgetLeft() {
        if left != LeftBehindTracker() { left = LeftBehindTracker() }
        keepLeftTasks([:])
    }
    /// The minute's own read: due once nothing read for a minute and none is under way. It counts from when one began, so one that failed
    /// waits its minute too.
    func leftReadDue(at now: Date) -> Bool {
        func recent(_ date: Date?) -> Bool { date.map { (0..<AppHistoryKeeper.backgroundPace).contains(now.timeIntervalSince($0)) } ?? false }
        guard leftRead == nil, !recent(left.newest), !recent(lastLeftRead) else { return false }
        lastLeftRead = now
        return true
    }

    func observeIdle(_ sessions: [AgentSession], at date: Date) { idle.observe(sessions, at: date) }

    func observeEnded(_ sessions: [AgentSession], at date: Date, tools: Set<AgentTool> = AgentTool.all) {
        ended.observe(sessions, at: date, tools: tools, cost: \.cpuSeconds)
    }
}
