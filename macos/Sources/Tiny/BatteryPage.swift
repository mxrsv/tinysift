import Foundation

/// What the Battery page says, worked out from what was read, so the popover and the window cannot word it differently
/// (spec, Battery; R2, R9). Nothing here reads anything.
enum BatteryPage {
    /// One switch for the app list on both surfaces. The owner may turn it off before this merges (criterion 16): `false` hides the
    /// list and stops every energy read that feeds it, leaving the battery part alone.
    static let showsApps = true
    /// The shortest span the popover ranks. 30 s ranked sanely in the 2026-11-02 probe; 6 s kept the top two and
    /// was noisier, and nothing shorter was checked.
    static let minimumWindow: TimeInterval = 30
    /// The Battery screen ranks sooner than the popover: it ranks since it opened and keeps refining every sample, so a list that
    /// is a little noisy at first settles, where an empty panel for half a minute reads as broken. 6 s kept the top two.
    static let windowMinimum: TimeInterval = 6

    static let firstOpenCopy = "Apps show next time you open this."
    static let quietCopy = "No app is using much."
    /// For a counter that reports nothing anywhere (`EnergyOutcome.unavailable`): not a quiet machine, so it never reuses `quietCopy`.
    static let unavailableCopy = "App energy is not available on this Mac."

    /// The Battery item and page exist for a Mac with an internal battery that has answered. Not before the first tick (`nil`), and
    /// never on a Mac without one (`absent`). An `unreadable` Mac is listed, with its figures unavailable.
    static func isListed(_ availability: BatteryAvailability?) -> Bool {
        switch availability {
        case .reading?, .unreadable?: true
        case .absent?, nil: false
        }
    }

    /// Process energy is read only for a listed battery and only while the app list is on (R9).
    static func readsEnergy(_ availability: BatteryAvailability?, showsApps: Bool = BatteryPage.showsApps) -> Bool {
        showsApps && isListed(availability)
    }

    /// `nil` when the page is not listed. An unreadable battery gives a headline whose every figure is unavailable.
    static func headline(_ availability: BatteryAvailability?) -> BatteryHeadline? {
        switch availability {
        case .reading(let reading)?: BatteryHeadline(percent: reading.percent, state: reading.state, minutes: reading.minutes)
        case .unreadable?: BatteryHeadline(percent: nil, state: nil, minutes: nil)
        case .absent?, nil: nil
        }
    }

    /// Under an hour is `24 min`, whole hours are `3 h`, anything between is `3 h 12 min`.
    static func duration(minutes: Int) -> String {
        guard minutes >= 60 else { return "\(minutes) min" }
        let rest = minutes % 60
        return rest == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(rest) min"
    }
}

/// The words for the battery's level and state. The popover shows `line` under the level; the window splits the same facts
/// into `stateWords`, `timeKey` and `timeText`. A field macOS did not give is `nil` or a dash, never an estimate.
struct BatteryHeadline: Equatable, Sendable {
    let percent: Int?
    let state: BatteryPowerState?
    let minutes: Int?

    /// The rail's and the sidebar's value.
    var percentText: String { percent.map { "\($0)%" } ?? PopoverReadings.unavailable }
    /// The system's own low-battery warning, for the red tone. The words are the same as for any time on battery.
    var isLow: Bool { state == .low }
    /// For the bolt beside the words.
    var isCharging: Bool { state == .charging }

    var stateWords: String? {
        switch state {
        case .onBattery?, .low?: "On battery"
        case .charging?: "Charging"
        case .pluggedNotCharging?: "Plugged in, not charging"
        case nil: nil
        }
    }

    /// The label above `timeText`: time to full while charging, time to empty otherwise.
    var timeKey: String { state == .charging ? "Full in" : "Time left" }

    /// `3 h`, `24 min`. `nil` when macOS has no estimate, and on the charger with nothing to charge.
    var timeText: String? {
        switch state {
        case .onBattery?, .low?, .charging?: minutes.flatMap { $0 > 0 ? BatteryPage.duration(minutes: $0) : nil }
        case .pluggedNotCharging?, nil: nil
        }
    }

    /// `On battery, 3 h left`, `Charging, full in 48 min`, `Plugged in, not charging`. Without minutes it is the state words alone.
    var line: String? {
        guard let words = stateWords else { return nil }
        guard let time = timeText else { return words }
        return state == .charging ? "\(words), full in \(time)" : "\(words), \(time) left"
    }
}

/// How fast the level is falling, from the recorded levels (spec, Battery: `Drain` shows only on battery and stays unavailable
/// until enough has been recorded).
enum BatteryDrain: Equatable, Sendable {
    /// Not on battery, or no state known: there is nothing to drain and the window leaves `Drain` out.
    case hidden
    /// On battery, but the newest stretch is too short or has not lost a whole percent yet.
    case unavailable
    /// Percent of the battery per hour.
    case rate(Double)

    /// The newest unbroken stretch on battery must span at least this long and have lost at least `minimumFall` percent. The level
    /// moves in whole percents, so a shorter or flatter stretch shows 0 or 6 %/h for a Mac that is using 3. A simulation of
    /// whole-percent steps sampled every 10 s, at 3 to 14 %/h and every phase of the step, kept the slope within 13% of the true
    /// rate from these two limits on; a 10-minute limit with a one-percent fall was off by up to 2x at 3 to 6 %/h.
    static let minimumSpan: TimeInterval = 15 * 60
    static let minimumFall = 2.0

    /// Only the newest stretch counts. A sample that is charging, plugged in, without a state or without a level ends it, and so
    /// does a silence longer than `MachineRecord.gapThreshold` (a sleep). The rate is the least-squares slope through the stretch,
    /// which reads whole-percent steps better than the difference of two ends.
    static func measure(_ record: MachineRecord, minimumSpan: TimeInterval = BatteryDrain.minimumSpan) -> BatteryDrain {
        guard record.samples.last?.onBattery == true else { return .hidden }
        var stretch: [(at: Date, percent: Double)] = []
        for sample in record.samples.reversed() {
            guard sample.onBattery == true, let percent = sample.batteryPercent else { break }
            if let newer = stretch.last, newer.at.timeIntervalSince(sample.at) > MachineRecord.gapThreshold { break }
            stretch.append((sample.at, percent))
        }
        guard let newest = stretch.first, let oldest = stretch.last, newest.at.timeIntervalSince(oldest.at) >= minimumSpan,
              oldest.percent - newest.percent >= minimumFall else { return .unavailable }
        let hours = stretch.map { $0.at.timeIntervalSince(oldest.at) / 3600 }
        let meanHours = hours.reduce(0, +) / Double(hours.count)
        let meanPercent = stretch.map(\.percent).reduce(0, +) / Double(stretch.count)
        let spread = hours.map { ($0 - meanHours) * ($0 - meanHours) }.reduce(0, +)
        guard spread > 0 else { return .unavailable }
        let covariance = zip(hours, stretch).map { ($0 - meanHours) * ($1.percent - meanPercent) }.reduce(0, +)
        let fall = -covariance / spread
        return fall > 0 ? .rate(fall) : .unavailable
    }

    /// `14% per hour`. `nil` when `Drain` is hidden; a dash when it is unavailable.
    var text: String? {
        switch self {
        case .hidden: nil
        case .unavailable: PopoverReadings.unavailable
        case .rate(let rate): rate < 1 ? "Under 1% per hour" : "\(Int(rate.rounded()))% per hour"
        }
    }
}
