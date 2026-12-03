import Foundation
import TinyEngine

/// Where a reading popover's one button goes (OV10).
enum OverviewPopoverAction: Equatable {
    case openCPU, openRAM, openNetwork, openBattery, findSpace

    var title: String {
        switch self {
        case .openCPU: "Open CPU"
        case .openRAM: "Open RAM"
        case .openNetwork: "Open Network"
        case .openBattery: "Open Battery"
        case .findSpace: "Find space"
        }
    }
}

/// The readings of the board that open a popover (OV10).
enum OverviewReading: String {
    case cpu = "CPU", ram = "RAM", disk = "Disk", network = "Network", battery = "Battery"
}

/// What a reading's popover lists (OV10): a header, a few facts and at most one button. Choosing a tile opens it; Esc or a click
/// outside closes it.
struct OverviewReadingPopover: Equatable {
    struct Fact: Equatable {
        let label: String
        let value: String
    }

    let title: String
    var trailing: String?
    let facts: [Fact]
    var action: OverviewPopoverAction?
    /// Why a figure is missing, said once under the facts.
    var note: String?

    static let unavailable = "—"
    private static let hour: TimeInterval = 3_600

    /// CPU: busy now, the load averages, the peak of the last hour (from the machine record).
    static func cpu(usage: FfiSystemUsage?, record: MachineRecord) -> OverviewReadingPopover {
        let busy = OverviewCPU(usage: usage).map { "\($0.percent)%" }
        let load = usage?.loadAverage.map { [$0.one, $0.five, $0.fifteen].map { ResourceFormat.decimal($0, digits: 1) }.joined(separator: " / ") }
        let peak = record.samples(last: hour).compactMap(\.cpu).max().map { ResourceFormat.percent($0) }
        return OverviewReadingPopover(
            title: "CPU", trailing: usage?.cpuBrand,
            facts: [Fact(label: "Busy", value: busy ?? unavailable), Fact(label: "Load 1 / 5 / 15 min", value: load ?? unavailable),
                    Fact(label: "Peak in the last hour", value: peak ?? unavailable)],
            action: .openCPU)
    }

    /// RAM: used of the whole, swap, the peak of the last hour.
    static func ram(usage: FfiSystemUsage?, record: MachineRecord) -> OverviewReadingPopover {
        let ram = OverviewRAM(usage: usage)
        let used = ram.map { "\(OverviewRAM.text($0.used)) of \(OverviewRAM.text($0.total))" }
        let swap = usage.flatMap { usage -> String? in
            guard let used = usage.swapUsedBytes, let total = usage.swapTotalBytes else { return nil }
            return total == 0 ? "None in use" : OverviewRAM.text(used)
        }
        let peak = record.samples(last: hour).compactMap(\.memoryUsed).max().map(OverviewRAM.text)
        return OverviewReadingPopover(
            title: "RAM", trailing: nil,
            facts: [Fact(label: "In use", value: used ?? unavailable), Fact(label: "Swap", value: swap ?? unavailable),
                    Fact(label: "Peak in the last hour", value: peak ?? unavailable)],
            action: .openRAM)
    }

    /// Disk: free of the whole, the last day's change and the days left; the last two only when they are known.
    static func disk(capacity: FfiDiskCapacity?, record: DiskRecord) -> OverviewReadingPopover {
        guard let disk = OverviewDisk(capacity: capacity, record: record) else {
            return OverviewReadingPopover(title: "Disk", facts: [], action: nil, note: "Capacity is not available.")
        }
        var facts = [Fact(label: "Free", value: "\(disk.free) of \(ResourceFormat.fileBytes(disk.total))")]
        if let change = disk.change {
            let symbol = change.arrow.symbol
            facts.append(Fact(label: "Last \(change.hours) h", value: [symbol, change.amount].filter { !$0.isEmpty }.joined(separator: " ")))
            if let days = change.daysToFull { facts.append(Fact(label: "Full in", value: days)) }
        }
        return OverviewReadingPopover(title: "Disk", trailing: nil, facts: facts, action: .findSpace)
    }

    /// Network: the rates now and the fastest download of the last hour.
    static func network(usage: FfiSystemUsage?, record: MachineRecord, unit: NetworkSpeedUnit = .bytes) -> OverviewReadingPopover {
        let network = OverviewNetwork(usage: usage, record: record, unit: unit)
        let peak = record.samples(last: hour).compactMap(\.networkReceived).max().map { ResourceFormat.rate($0, unit: unit) }
        return OverviewReadingPopover(
            title: "Network", trailing: nil,
            facts: [Fact(label: "Down now", value: network.down ?? unavailable), Fact(label: "Up now", value: network.up ?? unavailable),
                    Fact(label: "Peak down in 1 h", value: peak ?? unavailable)],
            action: .openNetwork)
    }

    /// Battery: its state, the drain per hour while on battery, health and cycles, and a button to the Battery page.
    static func battery(_ battery: OverviewBattery, health: BatteryHealth?, record: MachineRecord) -> OverviewReadingPopover {
        var facts = [Fact(label: "State", value: battery.stateWord)]
        if battery.state == .onBattery || battery.state == .low {
            facts.append(Fact(label: "Draining", value: OverviewBatteryDrain.percentPerHour(record).map(OverviewBatteryDrain.text) ?? unavailable))
        }
        facts.append(Fact(label: "Health", value: health?.percent.map { "\($0)%" } ?? unavailable))
        facts.append(Fact(label: "Cycles", value: health?.cycles.map(String.init) ?? unavailable))
        return OverviewReadingPopover(title: "Battery", facts: facts, action: .openBattery)
    }
}
