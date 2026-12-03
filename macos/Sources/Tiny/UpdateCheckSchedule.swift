import Foundation

/// When the background check refreshes Homebrew's index (UP1): at launch or on the hourly
/// tick, once more than a day has passed since the last attempt. An attempt is a refresh that ran to an end (`refreshed` or
/// `ended`); one that never started (`deferred`, or it could not start) or found no network leaves the time where it was, so the
/// next tick tries again.
struct UpdateCheckSchedule: Equatable, Sendable {
    static let refreshInterval: TimeInterval = 24 * 60 * 60
    /// How often a TinySift that stays open asks whether a refresh is due.
    static let tick: Duration = .seconds(60 * 60)

    let lastRefreshAttempt: Date?
    /// The last list read that loaded; kept for the budget and the record, never a reason to refresh.
    let lastListRead: Date?

    static let never = UpdateCheckSchedule(lastRefreshAttempt: nil, lastListRead: nil)

    /// Due when more than a day has passed since the last attempt. A last attempt in the future (the clock was set back) is due too,
    /// or the check would wait for the clock to catch up.
    func refreshDue(at now: Date) -> Bool {
        guard let last = lastRefreshAttempt else { return true }
        return now < last || now.timeIntervalSince(last) > Self.refreshInterval
    }

    /// The schedule after a refresh asked at `now`; `nil` is a refresh that could not start.
    func recording(_ outcome: IndexRefreshOutcome?, at now: Date) -> UpdateCheckSchedule {
        switch outcome {
        case .refreshed?, .ended?: UpdateCheckSchedule(lastRefreshAttempt: now, lastListRead: lastListRead)
        case .deferred?, .offline?, nil: self
        }
    }

    func recordingListRead(at now: Date) -> UpdateCheckSchedule {
        UpdateCheckSchedule(lastRefreshAttempt: lastRefreshAttempt, lastListRead: now)
    }
}

/// The background check's memory across launches, in the app's defaults. Not a setting: `AppSettings.reset()` leaves it.
struct AppUpdatesStore {
    enum Key {
        static let lastRefreshAttempt = "appUpdates.lastRefreshAttempt"
        static let lastListRead = "appUpdates.lastListRead"
        /// The Applications row's outcome the person last saw in a visible window (UP5).
        static let seenUpdates = "appUpdates.seenUpdates"
    }

    let defaults: UserDefaults

    var schedule: UpdateCheckSchedule {
        UpdateCheckSchedule(lastRefreshAttempt: defaults.object(forKey: Key.lastRefreshAttempt) as? Date,
                            lastListRead: defaults.object(forKey: Key.lastListRead) as? Date)
    }

    func save(_ schedule: UpdateCheckSchedule) {
        defaults.set(schedule.lastRefreshAttempt, forKey: Key.lastRefreshAttempt)
        defaults.set(schedule.lastListRead, forKey: Key.lastListRead)
    }

    var seenUpdates: String? { defaults.string(forKey: Key.seenUpdates) }

    func saveSeen(_ id: String) { defaults.set(id, forKey: Key.seenUpdates) }
}
