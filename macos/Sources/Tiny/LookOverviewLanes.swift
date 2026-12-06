import SwiftUI

// Overview's two lanes in look v2 (LV-O1, LV-O3, LV-C2, LV-C7;
// owner items 2, 9 and 14). Mock, `nOverview` `.lanes`: CPU
// and Memory as lanes of `LookLaneChart` on one time axis, no cards, each in its data tone. The mock's Network lane is gone since 2026-11-28
// with the Network page (HN3). Disk is not a lane: its figure is the Storage block's (LV-O2).
// A lane keeps its tone in a warning; the state shows on the figure and the icon beside the name only.
//
// Public API
//   LookOverviewLanes.make(_:openCPU:openMemory:)   the lanes the page draws: a click on CPU or Memory opens its page (item 2)
//   LookOverviewLanes.axis(_:)                       the labels under them, from the span the lines draw

enum LookOverviewLanes {
    static func make(_ model: LookOverviewModel, openCPU: @escaping () -> Void, openMemory: @escaping () -> Void) -> [LookLaneChart.Lane] {
        make(cpu: model.cpu, memory: model.memory, openCPU: openCPU, openMemory: openMemory)
    }

    static func make(cpu cpuReading: LookReading, memory memoryReading: LookReading,
                     openCPU: @escaping () -> Void, openMemory: @escaping () -> Void) -> [LookLaneChart.Lane] {
        [cpu(cpuReading, open: openCPU), memory(memoryReading, open: openMemory)]
    }

    /// Nothing recorded yet draws no labels: there is no span to name.
    static func axis(_ model: LookOverviewModel) -> [String] {
        guard model.history.newest != nil else { return [] }
        return LookOverviewAxis.labels(span: model.span)
    }

    /// The reading with its figure apart from the unit the lane draws after it (`36` and `%`).
    private static func apart(_ reading: LookReading) -> LookReading {
        var reading = reading
        reading.figure = reading.figure.map { LookOverviewFigure.split($0).number }
        return reading
    }

    private static func cpu(_ reading: LookReading, open: @escaping () -> Void) -> LookLaneChart.Lane {
        LookLaneChart.Lane(name: "CPU", symbol: "cpu", reading: apart(reading),
                           series: [.init(name: "CPU", line: reading.line, tone: Theme.Look.cpu, format: { ResourceFormat.percent($0) })],
                           unit: unit(reading), open: open)
    }

    /// The unit follows a figure (`%`, `GB`): while the reading warms up or is unavailable the lane draws `—` or the word alone.
    private static func unit(_ reading: LookReading) -> String? { reading.figure.flatMap { LookOverviewFigure.split($0).unit } }

    private static func memory(_ reading: LookReading, open: @escaping () -> Void) -> LookLaneChart.Lane {
        LookLaneChart.Lane(name: "Memory", symbol: "memorychip", reading: apart(reading),
                           series: [.init(name: "Memory", line: reading.line, tone: Theme.Look.memory, format: { ResourceFormat.bytes($0) })],
                           unit: unit(reading), open: open)
    }
}
