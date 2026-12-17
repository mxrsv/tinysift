import Foundation
import TinyEngine

/// Every number the app prints goes through here, so a percentage and a size always share the user's decimal mark.
/// `FormatStyle` follows the locale; a percentage is that locale's decimal plus a plain "%" (never the `.percent`
/// style, which spaces it in some locales), so the hero, list, cards, tiles and inspector read alike everywhere.
/// `locale` exists so a test can pin one; `bytes` has none because `ByteCountFormatter` always uses the current locale.
enum ResourceFormat {
    /// `value` is already a percentage (100 = one core).
    static func percent(_ value: Double) -> String { percent(value, digits: 0) }
    static func percent(_ value: Double, digits: Int, locale: Locale = .autoupdatingCurrent) -> String {
        decimal(value, digits: digits, locale: locale) + "%"
    }
    static func share(_ fraction: Double) -> String { share(fraction, locale: .autoupdatingCurrent) }
    static func share(_ fraction: Double, locale: Locale) -> String { percent(fraction * 100, digits: 1, locale: locale) }
    static func decimal(_ value: Double, digits: Int, locale: Locale = .autoupdatingCurrent) -> String {
        value.formatted(.number.precision(.fractionLength(digits)).locale(locale))
    }
    /// A number this file printed, as the value and decimals it shows ("3,21" in a comma locale: 3.21 and 2), so a hero can
    /// count up to it in the same format. `nil` unless `decimal` gives back exactly `text`.
    static func countable(_ text: String, locale: Locale = .autoupdatingCurrent) -> (value: Double, digits: Int)? {
        guard let value = try? Double(text, format: .number.locale(locale)) else { return nil }
        let digits = text.components(separatedBy: locale.decimalSeparator ?? ".").dropFirst().first?.count ?? 0
        return decimal(value, digits: digits, locale: locale) == text ? (value, digits) : nil
    }
    static func processes(_ count: Int) -> String { count == 1 ? "1 process" : "\(Self.count(count)) processes" }
    static func count(_ value: Int) -> String { value.formatted() }

    /// Disk and file sizes in decimal units, as Finder shows them (RAM stays binary in `bytes`).
    /// "0 KB", never ByteCountFormatter's "Zero KB".
    static func fileBytes(_ value: UInt64) -> String {
        fileFormatter.string(fromByteCount: Int64(clamping: value))
    }

    /// A disk size on the board, its sheets and its toasts: decimal units as Finder counts, one rounding rule per unit so a free figure
    /// and its whole match (Visual axes rule 6): whole MB under 1 GB, one decimal in GB and in TB (`69.5 GB free`, `of 494.4 GB`).
    static func diskSize(_ bytes: UInt64, locale: Locale = .autoupdatingCurrent) -> String {
        let value = Double(bytes)
        if value >= 999.95e9 { return decimal(value / 1e12, digits: 1, locale: locale) + " TB" }
        if value >= 999.5e6 { return decimal(value / 1e9, digits: 1, locale: locale) + " GB" }
        return decimal(value / 1e6, digits: 0, locale: locale) + " MB"
    }

    /// Memory in use of the whole in one binary unit, written once so a 1x tile holds it (`14.8 of 24 GB`): the part to one decimal and
    /// the whole as macOS names it, whole. The unit follows the whole: whole MB under 1 GB, one decimal each from 1 TB.
    static func memoryOf(used: UInt64, total: UInt64, locale: Locale = .autoupdatingCurrent) -> String {
        let gib = Double(1 << 30), mib = Double(1 << 20)
        let (part, whole) = (Double(used), Double(total))
        if whole / gib >= 1_023.5 {
            return "\(decimal(part / (gib * 1_024), digits: 1, locale: locale)) of \(decimal(whole / (gib * 1_024), digits: 1, locale: locale)) TB"
        }
        if whole >= gib { return "\(decimal(part / gib, digits: 1, locale: locale)) of \(decimal(whole / gib, digits: 0, locale: locale)) GB" }
        return "\(decimal(part / mib, digits: 0, locale: locale)) of \(decimal(whole / mib, digits: 0, locale: locale)) MB"
    }

    /// Built once: `fileBytes` runs per row of the Storage lists and `rate` on every menu bar tick. Configured here and never
    /// changed after, so formatting from any thread is safe.
    nonisolated(unsafe) private static let fileFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowsNonnumericFormatting = false
        return formatter
    }()

    nonisolated(unsafe) private static let rateFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .decimal
        formatter.allowsNonnumericFormatting = false
        formatter.zeroPadsFractionDigits = false
        return formatter
    }()

    static func bytes(_ value: Double) -> String {
        guard value >= 1 else { return "0 KB" }
        return ByteCountFormatter.string(fromByteCount: Int64(clamping: UInt64(max(0, value))), countStyle: .memory)
    }

    /// The one place a network rate is formatted (MO2). Bytes read as the kernel and every network tool count them: "1.2 MB/s",
    /// "0 KB/s" for a measured silence. Bits are the same rate times 8, in decimal units: "9.6 Mbps", "0 bps".
    static func rate(_ bytesPerSecond: Double, unit: NetworkSpeedUnit) -> String {
        switch unit {
        case .bytes:
            return rateFormatter.string(fromByteCount: Int64(clamping: UInt64(max(0, bytesPerSecond)))) + "/s"
        case .bits:
            let units = ["bps", "Kbps", "Mbps", "Gbps"]
            var value = max(0, bytesPerSecond) * 8
            var index = 0
            while index < units.count - 1 && value.rounded() >= 1_000 {
                value /= 1_000
                index += 1
            }
            // One decimal below 100, none from there on, and no trailing zero: "1.2", "12.4", "124".
            let digits = value < 100 ? 1 : 0
            return value.formatted(.number.precision(.fractionLength(0...digits)).locale(.autoupdatingCurrent)) + " " + units[index]
        }
    }

    /// "+420 MB" or "−12 MB" (a real minus sign); a measured zero reads "No change".
    static func signedBytes(_ delta: Double) -> String {
        guard abs(delta) >= 1 else { return "No change" }
        return (delta > 0 ? "+" : "−") + bytes(abs(delta))
    }

    /// The real distance between the first and last sample, never the nominal window and never rounded up by
    /// more than one sample: whole seconds below 120 s, then whole minutes, where a span within one sample
    /// interval of a minute counts as that minute (pruning keeps a full window at 298 to 300 s, which is "5 min").
    static func span(_ seconds: TimeInterval) -> String {
        seconds < 120 ? "\(Int(seconds.rounded(.down))) s" : "\(Int(((seconds + ResourceSeries.sampleInterval) / 60).rounded(.down))) min"
    }

    static func clock(_ date: Date) -> String {
        date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute().second())
    }

    /// A start time in the user's locale ("Oct 8, 12:18 PM"), or why there is none.
    static func started(_ unix: Int64?) -> String {
        guard let unix else { return "Unavailable" }
        return Date(timeIntervalSince1970: TimeInterval(unix)).formatted(.dateTime.month(.abbreviated).day().hour().minute())
    }

    /// What a share of RAM counts, for the help of every figure that shows one.
    static let shareMeaning = "Memory ÷ total RAM. Compressed and swapped pages count at full size."

    /// One CPU number for a list row; `nil` when the app has no reading.
    static func cpu(_ group: AppGroup) -> String? { group.cpuPercent.map(percent) }
    static func memory(_ group: AppGroup) -> String? { group.memoryBytes.map { bytes(Double($0)) } }

    /// One process's CPU; a missing reading says why (unreadable, or still warming up) and is never zero.
    static func cpu(_ process: FfiProcessInfo, digits: Int = 1, locale: Locale = .autoupdatingCurrent) -> String {
        guard let value = process.cpuPercent, process.cpuMeasured else { return process.memoryBytes == nil ? "Unavailable" : "Warming up" }
        return percent(Double(value), digits: digits, locale: locale)
    }
    static func memory(_ process: FfiProcessInfo) -> String { process.memoryBytes.map { bytes(Double($0)) } ?? "Unavailable" }
}

extension NetworkSpeedUnit {
    /// What the `Network speed` control and every rate call it.
    var title: String { self == .bytes ? "MB/s" : "Mbps" }
}

/// A big number with an optional small unit beside it, or the reason there is no number.
enum ResourceReading: Equatable {
    case number(String, unit: String)
    case text(String)
}

extension AppState {
    /// "last 45 s": the window's real span.
    func windowText(of series: ResourceSeries) -> String? {
        series.span.map { "last \(ResourceFormat.span($0))" }
    }

    /// The two labels describe the drawn time domain, which can exceed an app's own recorded span.
    func axisLabels(in domain: ClosedRange<Date>) -> (start: String, end: String) {
        ("\(ResourceFormat.span(domain.upperBound.timeIntervalSince(domain.lowerBound))) ago", "now")
    }

    /// Whole-machine CPU, as the latest raw sample; a missing number says why.
    var cpuReading: ResourceReading {
        if let value = systemUsage?.cpuPercent { return .number(ResourceFormat.decimal(Double(value), digits: 1), unit: "%") }
        return .text(sampledAt == nil ? (listError == nil ? "—" : "Unavailable") : systemUsage?.cpuWarmingUp == true ? "Warming up" : "Unavailable")
    }

    var memoryUsedFraction: Double? {
        guard let used = systemUsage?.memoryUsedBytes, let total = systemUsage?.memoryTotalBytes, total > 0 else { return nil }
        return Double(used) / Double(total)
    }

    var memoryReading: ResourceReading {
        memoryUsedFraction.map { .number(ResourceFormat.decimal($0 * 100, digits: 1), unit: "%") }
            ?? .text(sampledAt == nil && listError == nil ? "—" : "Unavailable")
    }

    /// "16.8 GB" and "24 GB".
    var memoryUsedParts: (used: String, total: String)? {
        guard let used = systemUsage?.memoryUsedBytes, let total = systemUsage?.memoryTotalBytes else { return nil }
        return (ResourceFormat.bytes(Double(used)), ResourceFormat.bytes(Double(total)))
    }

    /// "16.8 GB of 24 GB"; before the first sample, that it is still connecting.
    var memoryUsedText: String {
        memoryUsedParts.map { "\($0.used) of \($0.total)" } ?? (sampledAt == nil && listError == nil ? "Connecting…" : "System memory is unavailable")
    }

    /// The muted line beside a screen title.
    var screenSubtitle: String {
        let usage = systemUsage
        if sampledAt == nil, [.cpu, .memory, .network].contains(screen) { return "Connecting…" }
        switch screen {
        case .cpu:
            let cores = usage?.logicalCores.map { "\($0) logical cores" }
            return [usage?.cpuBrand, cores].compactMap { $0 }.joined(separator: " · ").nonEmpty ?? "Processor details unavailable"
        case .memory:
            guard let total = usage?.memoryTotalBytes else { return "System memory is unavailable" }
            let unified = usage?.cpuBrand?.hasPrefix("Apple") == true
            return "\(ResourceFormat.bytes(Double(total))) \(unified ? "unified memory" : "memory")"
        case .overview:
            if snapshotIsCurrent { return "Live on this Mac" }
            if listError != nil { return sampledAt == nil ? "Readings unavailable" : "Showing last-known readings" }
            return sampledAt == nil ? "Checking this Mac…" : windowReads ? "Updating readings…" : "Sampling paused"
        case .agents, .network, .battery, .clean, .storage, .apps, .cachesLogs, .developer, .filesTrash, .smartClean, .largeFiles, .duplicates, .browsers, .projects, .docker, .loginItems: return screen.subtitle
        }
    }
}

extension String {
    fileprivate var nonEmpty: String? { isEmpty ? nil : self }
}
