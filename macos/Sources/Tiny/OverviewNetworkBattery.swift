import Foundation
import TinyEngine

/// What Overview's Network tile says (OV6): the rates now with neutral arrows, and what moved over the record's real span. Text only.
struct OverviewNetwork: Equatable {
    /// Bytes moved over the machine record, summed from its rates.
    struct Totals: Equatable {
        let received: UInt64
        let sent: UInt64
        /// The distance between the record's first and last sample, never the nominal window.
        let span: TimeInterval

        /// `1.8 GB down · 120 MB up in 6 h`; `in 2 h` after a launch two hours ago, `in 40 min` under an hour.
        var text: String { "\(downLine) · \(upLine)" }
        /// The tile's two lines (SP64): `1.8 GB down`, `120 MB up in 6 h`.
        var downLine: String { "\(ResourceFormat.fileBytes(received)) down" }
        var upLine: String { "\(ResourceFormat.fileBytes(sent)) up in \(OverviewNetwork.spanText(span))" }
    }

    /// `2.4 MB/s` (`19.2 Mbps` in bits); `nil` while the first sample sets the baseline or no interface could be read.
    let down: String?
    let up: String?
    let totals: Totals?

    init(usage: FfiSystemUsage?, record: MachineRecord, locked: Bool = false, unit: NetworkSpeedUnit = .bytes) {
        let rates = usage.flatMap { $0.networkWarmingUp ? nil : $0.network }
        down = rates.map { ResourceFormat.rate(Double($0.receivedBytesPerSecond), unit: unit) }
        up = rates.map { ResourceFormat.rate(Double($0.sentBytesPerSecond), unit: unit) }
        totals = locked ? nil : Self.totals(record)
    }

    private static let secondsPerHour: TimeInterval = 3_600
    private static let secondsPerMinute: TimeInterval = 60

    /// Each sample's rate covers the interval since the one before it, so it is multiplied by that interval. A silence longer than
    /// the record's gap threshold (a sleep, a hidden stretch) adds nothing; a sample without a rate adds nothing. `nil` when no
    /// interval of the record could be counted.
    static func totals(_ record: MachineRecord) -> Totals? {
        guard let first = record.samples.first?.at, let last = record.samples.last?.at, last > first else { return nil }
        var received = 0.0, sent = 0.0, counted = false
        for (earlier, later) in zip(record.samples, record.samples.dropFirst()) {
            let seconds = later.at.timeIntervalSince(earlier.at)
            guard seconds > 0, seconds <= MachineRecord.gapThreshold, let down = later.networkReceived, let up = later.networkSent else { continue }
            received += down * seconds
            sent += up * seconds
            counted = true
        }
        guard counted else { return nil }
        return Totals(received: UInt64(max(0, received)), sent: UInt64(max(0, sent)), span: last.timeIntervalSince(first))
    }

    /// The real span in words: whole hours from an hour on (`6 h`), minutes below it.
    static func spanText(_ span: TimeInterval) -> String {
        span >= secondsPerHour ? "\(Int((span / secondsPerHour).rounded())) h" : "\(max(1, Int(span / secondsPerMinute))) min"
    }
}

/// What Overview's Battery tile says (OV7), only on a Mac with an internal battery (R9). A value macOS did not give is unavailable,
/// never zero.
struct OverviewBattery: Equatable {
    /// 0 to 100; `nil` when the level could not be read.
    let percent: Int?
    /// `5h 8m left`, `1h 5m to full`, `Plugged in`.
    let timeLine: String
    /// `Health 91% · 412 cycles`.
    let healthLine: String
    let state: BatteryPowerState?

    /// macOS reports the battery low: the glyph takes the muted red and the time line says so (SP78).
    var isLow: Bool { state == .low }

    /// `nil` on a Mac without a battery, and before the first power read: the tile is only for a Mac that has one.
    init?(availability: BatteryAvailability?, health: BatteryHealth?) {
        switch availability {
        case .absent?, nil: return nil
        case .unreadable?:
            percent = nil
            timeLine = "Unavailable"
            state = nil
        case .reading(let reading)?:
            percent = reading.percent
            timeLine = Self.timeLine(reading)
            state = reading.state
        }
        healthLine = Self.healthLine(health)
    }

    static func timeLine(_ reading: BatteryReading) -> String {
        switch reading.state {
        case .onBattery?, .low?: reading.minutes.map { "\(duration($0)) left" } ?? "Time left unavailable"
        case .charging?: reading.minutes.map { "\(duration($0)) to full" } ?? "Charging"
        case .pluggedNotCharging?: "Plugged in"
        case nil: "Unavailable"
        }
    }

    static func healthLine(_ health: BatteryHealth?) -> String {
        let percent = health?.percent.map { "Health \($0)%" } ?? "Health unavailable"
        guard let cycles = health?.cycles else { return percent }
        return "\(percent) · \(cycles) cycles"
    }

    private static let minutesPerHour = 60

    /// `5h 8m`, `42m`.
    static func duration(_ minutes: Int) -> String {
        minutes < minutesPerHour ? "\(minutes)m" : "\(minutes / minutesPerHour)h \(minutes % minutesPerHour)m"
    }

    /// What the popover calls the state.
    var stateWord: String {
        switch state {
        case .onBattery?: "On battery"
        case .low?: "On battery, low"
        case .charging?: "Charging"
        case .pluggedNotCharging?: "Plugged in, not charging"
        case nil: "Unavailable"
        }
    }
}

/// How fast the battery has been draining (OV10): the percent lost over the last hour of time spent on battery, charging stretches
/// and silences left out. `nil` without enough time on battery to say.
enum OverviewBatteryDrain {
    static let window: TimeInterval = 3_600
    /// Under this much time on battery, a one-percent step is noise, not a pace.
    static let minimumSpan: TimeInterval = 15 * 60

    static func percentPerHour(_ record: MachineRecord) -> Double? {
        var lost = 0.0, seconds = 0.0
        let recent = record.samples(last: window)
        for (earlier, later) in zip(recent, recent.dropFirst()) {
            let step = later.at.timeIntervalSince(earlier.at)
            guard step > 0, step <= MachineRecord.gapThreshold, earlier.onBattery == true, later.onBattery == true,
                  let before = earlier.batteryPercent, let after = later.batteryPercent else { continue }
            lost += max(0, before - after)
            seconds += step
        }
        return seconds >= minimumSpan ? lost / seconds * window : nil
    }

    /// `14% per hour`, or `Under 1% per hour` for a battery that is barely moving.
    static func text(_ rate: Double) -> String {
        rate < 1 ? "Under 1% per hour" : "\(Int(rate.rounded()))% per hour"
    }
}
