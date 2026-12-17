import Foundation
import TinyEngine

@MainActor enum ResourceFormatTests {
    static func run() throws {
        try spanNeverOverclaims()
        try percentsAndSizesShareTheDecimalMark()
        try processReadingsAreNeverZeroByDefault()
        try firstSampleIsConnectingNotUnavailable()
        try inspectorAxisUsesSharedTimeDomain()
        try zeroFileSizeIsANumber()
        try heroNumbersCountInTheirOwnFormat()
        try ratesCountInDecimalUnits()
        try ratesReadInBytesAndInBits()
        try boardSizesHaveOneRulePerUnit()
        print("PASS: 10 format checks (span never over-claims, one decimal mark, process readings, connecting, shared chart axis, zero file size, countable hero numbers, byte rates, bit rates, the board's disk and memory sizes)")
    }

    /// The board's sizes come from here, never from a unit a model types: a disk in decimal units with one rounding rule per unit, and
    /// memory in binary units with the unit written once, so `14.8 of 24 GB` fits a 1x tile.
    private static func boardSizesHaveOneRulePerUnit() throws {
        let english = Locale(identifier: "en_US"), german = Locale(identifier: "de_DE")
        let gib = UInt64(1) << 30
        try check(ResourceFormat.diskSize(69_500_000_000, locale: english) == "69.5 GB" && ResourceFormat.diskSize(494_384_795_648, locale: english) == "494.4 GB",
                  "one decimal in GB, decimal units as Finder counts")
        try check(ResourceFormat.diskSize(400_000_000, locale: english) == "400 MB" && ResourceFormat.diskSize(999_600_000, locale: english) == "1.0 GB"
                  && ResourceFormat.diskSize(2_345_000_000_000, locale: english) == "2.3 TB" && ResourceFormat.diskSize(999_960_000_000, locale: english) == "1.0 TB",
                  "whole MB under 1 GB, a size that rounds up reads in the next unit, one decimal in TB")
        try check(ResourceFormat.diskSize(69_500_000_000, locale: german) == "69,5 GB", "the Mac's decimal mark")
        try check(ResourceFormat.memoryOf(used: UInt64(14.8 * Double(gib)), total: 24 * gib, locale: english) == "14.8 of 24 GB",
                  "memory: the part to one decimal, the whole as macOS names it")
        try check(ResourceFormat.memoryOf(used: 800 * gib, total: 1_536 * gib, locale: english) == "0.8 of 1.5 TB"
                  && ResourceFormat.memoryOf(used: 300 << 20, total: 512 << 20, locale: english) == "300 of 512 MB",
                  "the unit follows the whole")
        try check(ResourceFormat.memoryOf(used: UInt64(14.8 * Double(gib)), total: 24 * gib, locale: german) == "14,8 of 24 GB", "the Mac's decimal mark")
    }

    /// A hero counts up to the number it shows: the value and decimals come back from the text, in its locale.
    private static func heroNumbersCountInTheirOwnFormat() throws {
        let english = Locale(identifier: "en_US"), german = Locale(identifier: "de_DE")
        try check(ResourceFormat.countable("3.21", locale: english).map { $0.value == 3.21 && $0.digits == 2 } == true, "decimals")
        try check(ResourceFormat.countable("3,21", locale: german).map { $0.value == 3.21 && $0.digits == 2 } == true, "a comma decimal mark")
        try check(ResourceFormat.countable("360", locale: english).map { $0.value == 360 && $0.digits == 0 } == true, "whole numbers")
        try check(ResourceFormat.countable("1,234.5", locale: english).map { $0.value == 1_234.5 && $0.digits == 1 } == true, "grouping")
        try check(ResourceFormat.countable("12 GB", locale: english) == nil && ResourceFormat.countable("—", locale: english) == nil,
                  "anything but one plain number is shown as it is")
        let (number, _) = CleanCopy.byteParts(3_210_000_000)
        try check(ResourceFormat.countable(number) != nil, "a file size's number part counts in this Mac's locale: \(number)")
    }

    /// Network speed counts like every network tool, in decimal units, and a measured silence is a number.
    private static func ratesCountInDecimalUnits() throws {
        let bytes = { (value: Double) in ResourceFormat.rate(value, unit: .bytes) }
        try check(bytes(0) == "0 KB/s" || bytes(0) == "0 bytes/s", "a measured zero is a number: \(bytes(0))")
        try check(bytes(12_400_000).hasSuffix("/s") && bytes(12_400_000).contains("MB"), "decimal megabytes: \(bytes(12_400_000))")
        try check(bytes(1_000_000_000).contains("GB"), "a gigabyte is a thousand decimal megabytes: \(bytes(1_000_000_000))")
    }

    /// MO2: one formatter, two units. The same rate reads `1.2 MB/s` and `9.6 Mbps` (the locale's decimal mark), bits are the rate
    /// times 8 in decimal units, and a silence is a number in both.
    private static func ratesReadInBytesAndInBits() throws {
        let mark = Locale.autoupdatingCurrent.decimalSeparator ?? "."
        try check(ResourceFormat.rate(1_200_000, unit: .bytes) == "1\(mark)2 MB/s", "bytes: \(ResourceFormat.rate(1_200_000, unit: .bytes))")
        try check(ResourceFormat.rate(1_200_000, unit: .bits) == "9\(mark)6 Mbps", "bits: \(ResourceFormat.rate(1_200_000, unit: .bits))")
        let steps: [(Double, String)] = [(0, "0 bps"), (50, "400 bps"), (12_500, "100 Kbps"), (125_000, "1 Mbps"), (12_400_000, "99\(mark)2 Mbps"),
                                         (125_000_000, "1 Gbps"), (62_400_000, "499 Mbps"), (124_999_999, "1 Gbps"), (-5, "0 bps")]
        for (rate, text) in steps { try check(ResourceFormat.rate(rate, unit: .bits) == text, "\(rate) B/s reads \(text) in bits: \(ResourceFormat.rate(rate, unit: .bits))") }
        try check(NetworkSpeedUnit.bytes.title == "MB/s" && NetworkSpeedUnit.bits.title == "Mbps", "the control's labels")
    }

    /// Storage and Clean share one file-size format, and an empty folder reads "0 KB", not "Zero KB".
    private static func zeroFileSizeIsANumber() throws {
        try check(!ResourceFormat.fileBytes(0).contains("Zero") && ResourceFormat.fileBytes(0) == CleanCopy.bytes(0),
                  "zero is a number: \(ResourceFormat.fileBytes(0))")
        try check(ResourceFormat.fileBytes(48_000_000) == CleanCopy.bytes(48_000_000), "one file-size format")
    }

    private static func spanNeverOverclaims() throws {
        for (seconds, text) in [(0.4, "0 s"), (89.6, "89 s"), (119, "119 s"), (120, "2 min"), (149, "2 min"), (270, "4 min"), (298, "5 min"), (299.4, "5 min"), (300, "5 min")] {
            try check(ResourceFormat.span(seconds) == text, "span of \(seconds) s reads \(text), not \(ResourceFormat.span(seconds))")
        }
    }

    /// A percentage is the locale's decimal plus a plain "%", so it can never mix marks with a size.
    private static func percentsAndSizesShareTheDecimalMark() throws {
        let german = Locale(identifier: "de_DE"), english = Locale(identifier: "en_US"), french = Locale(identifier: "fr_FR")
        try check(ResourceFormat.percent(2.2, digits: 1, locale: german) == "2,2%", "de percent uses a comma, no space")
        try check(ResourceFormat.percent(2.2, digits: 1, locale: english) == "2.2%", "en percent uses a dot")
        try check(ResourceFormat.percent(24, digits: 0, locale: french) == "24%", "fr percent has no space before %")
        try check(ResourceFormat.share(0.245, locale: french) == "24,5%", "share uses the same convention")
        // `ByteCountFormatter` cannot be pinned, so compare both against the machine's own mark.
        let mark = Locale.autoupdatingCurrent.decimalSeparator ?? "."
        let size = ResourceFormat.bytes(95_212_134)
        try check(size.contains(mark), "a size uses the machine's decimal mark (\(size))")
        try check(ResourceFormat.percent(2.2, digits: 1).contains(mark) && ResourceFormat.percent(2.2, digits: 1).hasSuffix("%"),
                  "a percent on this machine uses the same mark as the size")
        try check(!ResourceFormat.decimal(135, digits: 0).contains(mark) && !ResourceFormat.percent(135).contains(" "),
                  "whole percents have no mark and no space")
    }

    private static func processReadingsAreNeverZeroByDefault() throws {
        let en = Locale(identifier: "en_US")
        try check(ResourceFormat.cpu(process(memory: nil, cpu: nil), locale: en) == "Unavailable", "restricted CPU")
        try check(ResourceFormat.cpu(process(memory: 4096, cpu: nil), locale: en) == "Warming up", "CPU warmup")
        try check(ResourceFormat.cpu(process(memory: 4096, cpu: 0), locale: en) == "0.0%", "real zero CPU")
        try check(ResourceFormat.cpu(process(memory: 4096, cpu: 135), locale: en) == "135.0%", "per-core CPU over 100")
        try check(ResourceFormat.cpu(process(memory: 4096, cpu: 135), digits: 0, locale: en) == "135%", "digits are a parameter")
        try check(ResourceFormat.memory(process(memory: nil, cpu: nil)) == "Unavailable", "missing memory")
    }

    private static func firstSampleIsConnectingNotUnavailable() throws {
        let state = AppState()
        try check(state.memoryReading == .text("—") && state.memoryUsedText == "Connecting…", "before the first sample RAM is connecting")
        state.screen = .cpu
        try check(state.screenSubtitle == "Connecting…", "the CPU subtitle waits for the first sample")
        state.screen = .memory
        try check(state.screenSubtitle == "Connecting…", "the RAM subtitle waits for the first sample")
        state.apply(FfiProcessSnapshot(processes: [], sampledAt: 10, cpuMeasured: true,
                                       systemUsage: FfiSystemUsage(cpuPercent: nil, cpuWarmingUp: true, memoryUsedBytes: nil,
                                                                   memoryTotalBytes: nil, memoryAppsBytes: nil, memoryWiredBytes: nil, memoryCompressedBytes: nil, cpuCores: [], cpuBrand: nil, logicalCores: nil,
                                                                   loadAverage: nil, swapUsedBytes: nil, swapTotalBytes: nil,
                                                                   memoryPressure: nil)))
        try check(state.memoryReading == .text("Unavailable") && state.memoryUsedText == "System memory is unavailable",
                  "after a sample without memory RAM is unavailable")
        try check(state.screenSubtitle == "System memory is unavailable", "after a sample the subtitle says what is missing")
    }

    static func inspectorAxisUsesSharedTimeDomain() throws {
        let state = AppState()
        let row = FfiProcessInfo(pid: 100, name: "NewApp", user: nil, isCurrentUser: true, parentPid: nil,
                                 startTime: 240, cpuPercent: 10, cpuMeasured: true, memoryBytes: 1_024,
                                 executablePath: "/Applications/NewApp.app/Contents/MacOS/NewApp", refusal: nil)
        for at: UInt64 in [0, 240, 300] {
            state.apply(FfiProcessSnapshot(processes: at == 0 ? [] : [row], sampledAt: at, cpuMeasured: true,
                systemUsage: FfiSystemUsage(cpuPercent: 10, cpuWarmingUp: false, memoryUsedBytes: 1_024,
                    memoryTotalBytes: 4_096, memoryAppsBytes: nil, memoryWiredBytes: nil, memoryCompressedBytes: nil, cpuCores: [], cpuBrand: nil, logicalCores: nil, loadAverage: nil,
                    swapUsedBytes: nil, swapTotalBytes: nil, memoryPressure: nil)))
        }
        let appSeries = state.cpuSeries(of: state.groups[0])!
        try check(state.historyDomain?.lowerBound == Date(timeIntervalSince1970: 0)
                  && appSeries.span == 60, "the new app has a short history inside the shared five-minute domain")
        let labels = state.axisLabels(in: state.historyDomain!)
        try check(labels.start == "5 min ago" && labels.end == "now",
                  "Inspector time labels must describe the actual shared domain, not the shorter app history")
        try check(state.windowText(of: appSeries) == "last 60 s", "the app's own caption retains its real recorded span")
    }

    private static func process(memory: UInt64?, cpu: Float?) -> FfiProcessInfo {
        FfiProcessInfo(pid: 1, name: "fixture", user: nil, isCurrentUser: false, parentPid: nil, startTime: 10, cpuPercent: cpu,
                       cpuMeasured: cpu != nil, memoryBytes: memory, executablePath: nil, refusal: nil)
    }
}
