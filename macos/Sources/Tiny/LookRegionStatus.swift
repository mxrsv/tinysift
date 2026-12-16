import Foundation
import TinyEngine

// The toolbar status of CPU, Memory and Network, and the time labels under their lanes (LV-B4, LV-C4,
// LV-O3; items 14 and 15, 36). Mock,
// `pageStatus` and `timeAxis`. Logic only, so the native checks read it; the views are `LookLanePage` and `LookNetworkPage`.
//
// Public API
//   LookRegionStatus.cpu(_:), .memory(_:pressure:), .network(_:)   the page's status after its name: a state icon and the app's own
//                                                                    words (item 36), `Collecting…` before the first reading, nothing
//                                                                    when the reading could not be read
//   LookNetworkTraffic.heavy                                       the one constant above which traffic is heavy
//   LookLaneAxis.relative(span:), .clock(span:newest:)             the labels under a lane's chart

enum LookRegionStatus {
    /// `Normal`, `High load`, `Maxed out` (`Severity.word(for: .cpu)`); `Collecting…` while the first sample warms up; nil when CPU could
    /// not be read (its lane says `Unavailable`).
    static func cpu(_ reading: LookReading) -> LookPageStatus? {
        if reading.unavailable { return nil }
        guard reading.figure != nil else { return LookPageStatus(.none, collecting) }
        return .severity(reading.severity, reading.severity.word(for: .cpu))
    }

    /// `Thermal state Serious` or `Critical` in its tone while the Mac is hot (menubar-toasts T11); nil while it is not, and with the
    /// toasts' switch off.
    static func heat(_ thermal: ThermalLevel) -> LookPageStatus? {
        let severity = ActiveWarnings.severity(of: thermal)
        guard MenuBarToastSwitch.isOn, severity != .normal else { return nil }
        return .severity(severity, "Thermal state \(thermal.word)")
    }

    /// `Pressure normal`, `Pressure warning`, `Pressure critical`: macOS's pressure, as the title of the old card said it. nil while
    /// the pressure is unread (a Mac that gave no pressure says nothing rather than `normal`) and when memory could not be read.
    static func memory(_ reading: LookReading, pressure: Severity?) -> LookPageStatus? {
        if reading.unavailable { return nil }
        guard reading.figure != nil else { return LookPageStatus(.none, collecting) }
        guard let pressure else { return nil }
        return .severity(pressure, pressure == .normal ? "Pressure normal" : pressure.word(for: .memory))
    }

    /// `Heavy traffic` over `LookNetworkTraffic.heavy` of download, else `Normal traffic`; `Collecting…` while the rates warm up; nil
    /// when the rates could not be read (no interface answered), as CPU and Memory say nothing then. The app has no connectivity
    /// reading, so there is no `Connected` and no `Offline` (owner batch item 15).
    static func network(_ usage: FfiSystemUsage?) -> LookPageStatus? {
        guard let usage, !usage.networkWarmingUp else { return LookPageStatus(.none, collecting) }
        guard let rates = usage.network else { return nil }
        return LookNetworkTraffic.isHeavy(downloadBytesPerSecond: Double(rates.receivedBytesPerSecond))
            ? LookPageStatus(.warning, "Heavy traffic") : LookPageStatus(.ok, "Normal traffic")
    }

    static let collecting = "Collecting…"
    /// A list or card that could not be read at all (the readings beside it say `Unavailable` too).
    static let unavailable = "Unavailable"
}

/// Network's one threshold (owner batch item 15): 100 MB/s of download, in bytes whatever unit the user reads rates in.
enum LookNetworkTraffic {
    static let heavy = 100_000_000.0

    static func isHeavy(downloadBytesPerSecond: Double) -> Bool { downloadBytesPerSecond.isFinite && downloadBytesPerSecond > heavy }
}

/// The labels under a lane's chart, oldest first, as the mock's `timeAxis` writes them. The chart's x axis is the drawn span (a history
/// shorter than the range fills the width, DS68), so the labels divide that span evenly.
enum LookLaneAxis {
    /// `15 min ago`, `10`, `5`, `Now`: how long before now each tick falls, whole minutes or hours; a span under 90 s is `N s ago`, `Now`.
    static func relative(span: TimeInterval) -> [String] {
        guard span.isFinite, span > 0 else { return [] }
        if span < shortest { return ["\(Int(span.rounded())) s ago", "Now"] }
        let hours = span > 3600 * 1.5
        let unit = hours ? 3600.0 : 60.0
        let steps = ticks(span)
        return (0...steps).map { index in
            let before = max(1, Int((span * Double(steps - index) / Double(steps) / unit).rounded()))
            if index == steps { return "Now" }
            return index == 0 ? "\(before) \(hours ? "h" : "min") ago" : "\(before)"
        }
    }

    /// Clock times, `06:00` to `07:00`, `count` of them evenly across `span` ending at `newest`.
    static func clock(span: TimeInterval, newest: Date?, count: Int = 6) -> [String] {
        guard let newest, span.isFinite, span > 0, count > 1 else { return [] }
        var labels = (0..<count).map { index in
            let back = span * Double(count - 1 - index) / Double(count - 1)
            return newest.addingTimeInterval(-back).formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute())
        }
        // A short record puts several ticks in one minute: the minute is said once, at its last tick, and the others stay blank in
        // their places, so the same time is never printed side by side.
        for index in labels.indices.dropLast() where labels[index] == labels[index + 1] { labels[index] = "" }
        return labels
    }

    static let shortest: TimeInterval = 90

    /// Intervals between ticks: 15 min in thirds (every 5), an hour in quarters, hours in thirds up to 6, a day in quarters.
    static func ticks(_ span: TimeInterval) -> Int {
        switch span {
        case ...900: 3
        case ...3600: 4
        case ...21_600: 3
        default: 4
        }
    }
}
