import Foundation
import Observation

// The disk measurement TinySift starts by itself, so there is something to compare with (spec 2026-12-13-widget-board, D314). It is
// the read-only measurement of the Disk sheet's own button.
//
// Public API
//   DiskMeasureRule.verdict(...)   when one may start; pure, the caller hands it the clock, the power and the quiet
//   DiskMeasureSchedule            the timer that asks the rule and starts `DiskBreakdownState.measure`

enum DiskMeasureRule {
    enum Verdict: Equatable { case notDue, noAccess, onBattery, busy, start }

    /// A little under a day, so a measurement taken each morning does not slip later every day.
    static let interval: TimeInterval = 20 * 3_600

    /// Due `interval` after the last finished measurement and the last one this schedule tried; a date after `now` (the clock was set
    /// back) counts as due. Without Full Disk Access none starts: the walk would make macOS ask about Desktop, Documents and other
    /// folders while nobody asked for anything.
    static func verdict(lastFinished: Date?, lastAttempt: Date?, now: Date, hasAccess: Bool, onMains: Bool, quiet: Bool) -> Verdict {
        let recent = [lastFinished, lastAttempt].compactMap { $0 }.contains { $0 <= now && now.timeIntervalSince($0) < interval }
        guard !recent else { return .notDue }
        guard hasAccess else { return .noAccess }
        guard onMains else { return .onBattery }
        return quiet ? .start : .busy
    }
}

@MainActor final class DiskMeasureSchedule {
    /// Kept across launches, so a measurement that failed or was stopped is not started again at every launch.
    static let lastAttemptKey = "diskMeasure.lastAttemptAt"

    private let state: AppState
    private let power: any PowerSource
    private let defaults: UserDefaults
    private let isOn: () -> Bool
    private let now: () -> Date
    private var timer: Task<Void, Never>?
    private(set) var isRunning = false

    init(state: AppState, power: any PowerSource, defaults: UserDefaults = .standard, isOn: @escaping () -> Bool = { DiskGrowthSwitch.isOn },
         now: @escaping () -> Date = Date.init) {
        self.state = state
        self.power = power
        self.defaults = defaults
        self.isOn = isOn
        self.now = now
    }

    private var lastAttempt: Date? {
        get { (defaults.object(forKey: Self.lastAttemptKey) as? Double).map(Date.init(timeIntervalSince1970:)) }
        set {
            if let newValue { defaults.set(newValue.timeIntervalSince1970, forKey: Self.lastAttemptKey) } else { defaults.removeObject(forKey: Self.lastAttemptKey) }
        }
    }

    func verdict() -> DiskMeasureRule.Verdict {
        DiskMeasureRule.verdict(lastFinished: state.breakdown.result?.at, lastAttempt: lastAttempt, now: now(),
                                hasAccess: state.breakdown.accessObserved(), onMains: power.isOnMains,
                                quiet: state.isQuietForScheduledScan && !state.breakdown.blocked)
    }

    /// Starts a measurement when one is due. The returned task ends with it.
    @discardableResult
    func check() -> Task<Void, Never>? {
        guard isOn(), !isRunning, !state.breakdown.isMeasuring, verdict() == .start,
              let measurement = state.breakdown.measure(showingDisk: false) else { return nil }
        lastAttempt = now()
        isRunning = true
        stepAsideForPerson()
        return Task { [weak self] in
            await measurement.value
            self?.isRunning = false
        }
    }

    /// A measurement holds up every clean, so one nobody asked for stops when the person opens a sheet, and is tried again at a later
    /// check. The Disk sheet shows it instead, with its own Stop.
    private func stepAsideForPerson() {
        guard isRunning, state.breakdown.isMeasuring else { return }
        if state.holdsUpPerson {
            lastAttempt = nil
            state.breakdown.cancel()
            return
        }
        withObservationTracking {
            _ = state.holdsUpPerson
            _ = state.breakdown.phase
        } onChange: { [weak self] in
            Task { @MainActor in self?.stepAsideForPerson() }
        }
    }

    /// Looks shortly after launch, then as often as the scheduled scan does. The switch is read at each look, so the Develop menu works at once.
    func start() {
        timer?.cancel()
        timer = Task { [weak self] in
            try? await Task.sleep(for: ScheduledScan.firstCheck, tolerance: .seconds(5))
            while !Task.isCancelled {
                self?.check()
                try? await Task.sleep(for: ScheduledScan.checkEvery, tolerance: .seconds(60))
            }
        }
    }
}

extension AppState {
    /// A sheet other than Disk's is open on a visible window: what it does next may be a clean, which a measurement would hold up.
    fileprivate var holdsUpPerson: Bool {
        guard windowReads, let boardSheet else { return false }
        return boardSheet.kind != .disk
    }
}
