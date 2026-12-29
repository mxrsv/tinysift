import Foundation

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
    /// How long one that stepped aside, or that the app was quit in the middle of, waits.
    static let retryAfter: TimeInterval = 3_600
    /// How soon a running one notices the person: before they have found the button it would hold.
    private static let lookEvery: Duration = .milliseconds(250)

    private let state: AppState
    private let power: any PowerSource
    private let defaults: UserDefaults
    private let isOn: () -> Bool
    private let now: () -> Date
    private var timer: Task<Void, Never>?
    private(set) var isRunning = false
    private var steppedAside = false

    init(state: AppState, power: any PowerSource, defaults: UserDefaults = .standard, isOn: @escaping () -> Bool = { DiskGrowthSwitch.isOn },
         now: @escaping () -> Date = Date.init) {
        self.state = state
        self.power = power
        self.defaults = defaults
        self.isOn = isOn
        self.now = now
    }

    /// Seconds as `Date` holds them: converted to 1970 and back, one could land a hair after now, and a date after now is not trusted.
    private var lastAttempt: Date? {
        get { (defaults.object(forKey: Self.lastAttemptKey) as? Double).map(Date.init(timeIntervalSinceReferenceDate:)) }
        set {
            if let newValue { defaults.set(newValue.timeIntervalSinceReferenceDate, forKey: Self.lastAttemptKey) } else { defaults.removeObject(forKey: Self.lastAttemptKey) }
        }
    }

    func verdict() -> DiskMeasureRule.Verdict {
        DiskMeasureRule.verdict(lastFinished: state.breakdown.result?.at, lastAttempt: lastAttempt, now: now(),
                                hasAccess: state.breakdown.accessObserved(), onMains: power.isOnMains,
                                quiet: state.isQuietForDiskMeasure && !state.breakdown.blocked)
    }

    /// Starts a measurement when one is due. The returned task ends with it.
    @discardableResult
    func check() -> Task<Void, Never>? {
        guard isOn(), !isRunning, !state.breakdown.isMeasuring, verdict() == .start,
              let measurement = state.breakdown.measure(asked: false) else { return nil }
        // Only one that ends waits for the next day: quitting the app in the middle must not cost a day.
        waitForRetry()
        isRunning = true
        steppedAside = false
        let watch = Task { [weak self] in
            // Over with its one cancel: the next measurement may be the person's own.
            while !Task.isCancelled, let self, !self.stepAside() {
                try? await Task.sleep(for: Self.lookEvery)
            }
        }
        return Task { [weak self] in
            await measurement.value
            watch.cancel()
            guard let self else { return }
            if !self.steppedAside { self.lastAttempt = self.now() }
            self.isRunning = false
        }
    }

    /// A measurement holds up every clean and locks part of the Disk sheet, so one nobody asked for stops when the person comes to the
    /// app, and when the Mac leaves mains power or the switch goes off. It is tried again `retryAfter` later, not at the next check: each
    /// try starts the walk from the beginning.
    private func stepAside() -> Bool {
        guard state.breakdown.isMeasuring, state.personIsHere || !power.isOnMains || !isOn() else { return false }
        waitForRetry()
        steppedAside = true
        state.breakdown.cancel()
        return true
    }

    private func waitForRetry() { lastAttempt = now().addingTimeInterval(Self.retryAfter - DiskMeasureRule.interval) }

    /// Looks shortly after launch, then as often as the scheduled scan does. The switch is read at each look, so the Develop menu works at once.
    /// A distribution build cannot turn the switch on, so it keeps no timer.
    func start() {
        guard DevFlags.built else { return }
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
    /// The person is in the app: its window is in front, or the menu bar popover is open.
    var personIsHere: Bool { popoverReads || windowReads && isFront() }

    /// Nothing runs that a measurement would disturb, or that would disturb it, and nobody is waiting to use the app. A selection held in
    /// Smart Clean does not count, as it does for a scheduled scan: a measurement changes no list.
    fileprivate var isQuietForDiskMeasure: Bool {
        runningScans.isEmpty && runningWrite(besides: .storage) == nil && !actions.isRunning && !asleep && !personIsHere
    }
}
