import Foundation
import TinyEngine

/// What `MenuBarReadingValue.make` reads: the app's own newest figures, gathered by the caller. Nothing here is measured again.
struct MenuBarReadingInputs: Sendable {
    /// Whole-machine CPU in percent of all cores; `nil` while warming up or unread.
    var cpu: Double?
    var memoryUsed: UInt64?
    var memoryTotal: UInt64?
    var pressure: FfiMemoryPressure?
    /// Whole-machine bytes per second; `nil` while core sets its baseline.
    var networkReceived: UInt64?
    var networkSent: UInt64?
    var diskFree: UInt64?
    var diskTotal: UInt64?
    /// `nil` on a Mac without a battery.
    var battery: BatteryHeadline?
    var thermal = ThermalLevel.nominal
    /// Every limit window in force, with what is left of it.
    var limits: [AttentionLimit] = []
    var networkUnit = NetworkSpeedUnit.bytes

    init(cpu: Double? = nil, memoryUsed: UInt64? = nil, memoryTotal: UInt64? = nil, pressure: FfiMemoryPressure? = nil,
         networkReceived: UInt64? = nil, networkSent: UInt64? = nil, diskFree: UInt64? = nil, diskTotal: UInt64? = nil,
         battery: BatteryHeadline? = nil, thermal: ThermalLevel = .nominal, limits: [AttentionLimit] = [],
         networkUnit: NetworkSpeedUnit = .bytes) {
        self.cpu = cpu
        self.memoryUsed = memoryUsed
        self.memoryTotal = memoryTotal
        self.pressure = pressure
        self.networkReceived = networkReceived
        self.networkSent = networkSent
        self.diskFree = diskFree
        self.diskTotal = diskTotal
        self.battery = battery
        self.thermal = thermal
        self.limits = limits
        self.networkUnit = networkUnit
    }

    /// The whole-machine reading as the popover takes it: CPU and network read as `nil` while warming up.
    init(usage: FfiSystemUsage?, disk: FfiDiskCapacity?, battery: BatteryHeadline?, thermal: ThermalLevel, limits: [AttentionLimit],
         networkUnit: NetworkSpeedUnit) {
        self.init(cpu: usage.flatMap { $0.cpuWarmingUp ? nil : $0.cpuPercent.map(Double.init) },
                  memoryUsed: usage?.memoryUsedBytes, memoryTotal: usage?.memoryTotalBytes, pressure: usage?.memoryPressure,
                  networkReceived: usage.flatMap { $0.networkWarmingUp ? nil : $0.network?.receivedBytesPerSecond },
                  networkSent: usage.flatMap { $0.networkWarmingUp ? nil : $0.network?.sentBytesPerSecond },
                  diskFree: disk?.availableBytes, diskTotal: disk?.totalBytes, battery: battery, thermal: thermal, limits: limits,
                  networkUnit: networkUnit)
    }
}

/// One reading as the menu bar item draws it (BR2, BR4, BR11): its words and its colour. Built from figures the app already has, so
/// a reading that is not measured has no value and is drawn as a dash, never as zero.
struct MenuBarReadingValue: Hashable, Sendable {
    /// What the item draws for a value that is not measured.
    static let dash = PopoverReadings.unavailable

    let reading: MenuBarReading
    /// The reading's short tag: `CPU`, `RAM`, `FREE`, `BAT`, `THERMAL`, or an agent limit's window (`5-HOUR`, `WEEKLY`); `nil` for
    /// Network. The item draws no tag since 2026-12-15 (M25); only the limit's window is read, in the tooltip and VoiceOver (M20).
    let label: String?
    /// The agent limit's tool, which the item draws as its logo; `nil` for every other reading.
    var tool: AgentTool?
    /// The figure; `nil` when not measured. Network's is the download.
    var value: String?
    /// Network's upload; `nil` for every other reading, and for Network when not measured.
    var secondary: String?
    var severity = Severity.normal
    /// Battery only: the bolt beside the percent.
    var charging = false
    /// What the reading's ring shows, 0 to 1, as its own figure says it (menu bar spec, inferred): CPU's use, RAM's memory used, Free
    /// disk's free share, Battery's charge. `nil` for a reading drawn with a glyph (Agent limit's logo, Thermal's thermometer, Network's
    /// arrows) and for one not measured, whose ring is its track alone.
    var level: Double?

    /// The figure to draw: the value, or a dash.
    var displayValue: String { value ?? Self.dash }
    var displaySecondary: String? { reading == .network ? secondary ?? Self.dash : nil }

    /// What a Settings row shows (SE-57): the live value alone; Network's is its download. A reading that is not measured is a
    /// dash.
    var rowFigure: String { reading == .network ? "↓ " + displayValue : displayValue }

    /// VoiceOver reads each reading with its name (BR4).
    var spoken: String {
        switch reading {
        case .network: "Network, download \(displayValue), upload \(displaySecondary ?? Self.dash)"
        case .agentLimit: "\(tool?.displayName ?? "Agent") \(label ?? "") limit, \(value.map { $0 + " left" } ?? "not measured")"
        case .battery: "Battery \(displayValue)" + (charging ? ", charging" : "")
        default: "\(reading.title) \(displayValue)"
        }
    }
}

extension MenuBarReadingValue {
    /// The reading's value from the app's figures, or `nil` for one that has none to show: Agent limit while no limit is known (BR4)
    /// and Battery on a Mac without one.
    static func make(_ reading: MenuBarReading, _ inputs: MenuBarReadingInputs) -> MenuBarReadingValue? {
        switch reading {
        case .cpu: cpu(inputs)
        case .ram: ram(inputs)
        case .network: network(inputs)
        case .freeDisk: freeDisk(inputs)
        case .agentLimit: agentLimit(inputs)
        case .battery: battery(inputs)
        case .thermal: thermal(inputs)
        }
    }

    private static func cpu(_ inputs: MenuBarReadingInputs) -> MenuBarReadingValue {
        MenuBarReadingValue(reading: .cpu, label: MenuBarReading.cpu.label, value: inputs.cpu.map { ResourceFormat.percent($0) },
                            severity: .cpu(inputs.cpu), level: inputs.cpu.map { share($0 / 100) })
    }

    /// The RAM page's figure (`13.1 GB`); its colour is the pressure, never the share used (BR11).
    private static func ram(_ inputs: MenuBarReadingInputs) -> MenuBarReadingValue {
        MenuBarReadingValue(reading: .ram, label: MenuBarReading.ram.label,
                            value: inputs.memoryUsed.map { "\(LookOverviewModel.gigabytes(Double($0))) GB" }, severity: .memory(inputs.pressure),
                            level: ratio(inputs.memoryUsed, of: inputs.memoryTotal))
    }

    private static func network(_ inputs: MenuBarReadingInputs) -> MenuBarReadingValue {
        func rate(_ bytes: UInt64?) -> String? { bytes.map { ResourceFormat.rate(Double($0), unit: inputs.networkUnit) } }
        return MenuBarReadingValue(reading: .network, label: nil, value: rate(inputs.networkReceived), secondary: rate(inputs.networkSent))
    }

    /// The startup disk's free space in the decimal file units, coloured by how full the disk is.
    private static func freeDisk(_ inputs: MenuBarReadingInputs) -> MenuBarReadingValue {
        let used = inputs.diskFree.flatMap { free in inputs.diskTotal.map { $0 > free ? $0 - free : 0 } }
        return MenuBarReadingValue(reading: .freeDisk, label: MenuBarReading.freeDisk.label,
                                   value: inputs.diskFree.map(ResourceFormat.fileBytes),
                                   severity: inputs.diskTotal.map { .disk(usedBytes: used, totalBytes: $0) } ?? .normal,
                                   level: ratio(inputs.diskFree, of: inputs.diskTotal))
    }

    /// The window closest to running out, as the popover's Agents page names and colours it (`OverviewLimit.popoverSeverity`).
    private static func agentLimit(_ inputs: MenuBarReadingInputs) -> MenuBarReadingValue? {
        guard let closest = inputs.limits.filter({ $0.percentLeft.isFinite }).min(by: { $0.percentLeft < $1.percentLeft }) else { return nil }
        let limit = OverviewLimit(tool: closest.tool, window: AgentLimitWindow(label: closest.window, percentLeft: closest.percentLeft, resetsIn: "—"),
                                  now: Date())
        return MenuBarReadingValue(reading: .agentLimit, label: closest.window.uppercased(), tool: closest.tool, value: limit.figure,
                                   severity: limit.popoverSeverity)
    }

    /// A share held between 0 and 1.
    /// A level held to 0 to 1 and rounded to a hundredth, what a 14 pt ring can show: a new sample that moves only raw bytes leaves
    /// the state equal, so the item is not redrawn (`MenuBarController.refreshIcon`).
    private static func share(_ value: Double) -> Double { (min(max(value, 0), 1) * 100).rounded() / 100 }

    /// `part` of `whole`, or `nil` while either is unread or the whole is zero.
    private static func ratio(_ part: UInt64?, of whole: UInt64?) -> Double? {
        guard let part, let whole, whole > 0 else { return nil }
        return share(Double(part) / Double(whole))
    }

    /// The percent and the bolt while charging; the app gives a battery no colour (SE-54).
    private static func battery(_ inputs: MenuBarReadingInputs) -> MenuBarReadingValue? {
        guard let battery = inputs.battery else { return nil }
        return MenuBarReadingValue(reading: .battery, label: MenuBarReading.battery.label, value: battery.percent.map { "\($0)%" },
                                   charging: battery.isCharging, level: battery.percent.map { share(Double($0) / 100) })
    }

    /// macOS's state in words; SP25's colours (`ActiveWarnings`): `Fair` is ordinary warmth.
    private static func thermal(_ inputs: MenuBarReadingInputs) -> MenuBarReadingValue {
        let word = switch inputs.thermal {
        case .nominal: "Normal"
        case .fair: "Fair"
        case .serious: "Serious"
        case .critical: "Critical"
        }
        return MenuBarReadingValue(reading: .thermal, label: MenuBarReading.thermal.label, value: word,
                                   severity: ActiveWarnings.severity(of: inputs.thermal))
    }
}
