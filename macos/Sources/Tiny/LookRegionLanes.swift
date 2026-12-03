import SwiftUI

// The lanes of CPU, Memory and Network, as `LookLaneChart` takes them (LV-P1, LV-C2, LV-C7, LV-O3;
// items 14 and 15). Mock,
// `bigLane` on `nCpu`, `nMemory` and `nNetwork`: the figure in `total` type with its unit, one quiet line, the chart
// at its right in the category's tone. A lane keeps its tone in a warning: the state shows on the figure and the icon (LV-C7).
//
// Public API
//   LookRegionLanes.cpu(_:), .memory(_:)           the Usage lane and the Memory Usage lane, from the page's `LookReading`
//   LookRegionLanes.network(_:)                   Download and Upload, each its own lane on one clock

enum LookRegionLanes {
    /// `36 %` and `4.3 of 12 cores` in `cpu` cyan.
    static func cpu(_ reading: LookReading) -> LookLaneChart.Lane {
        let parts = LookFigureParts.split(reading.figure)
        return LookLaneChart.Lane(
            name: "Usage", symbol: AppState.Screen.cpu.icon, reading: Self.reading(reading, number: parts.number), series: [
                LookLaneChart.Series(name: "CPU", line: reading.line, tone: Theme.Look.cpu, format: { ResourceFormat.percent($0) })
            ], unit: parts.unit, figureStep: .total, alignsTop: true)
    }

    /// `14.8 GB` and `62% of 24 GB` in Memory's purple; the pressure is the toolbar's status, not a word in the card.
    static func memory(_ reading: LookReading) -> LookLaneChart.Lane {
        let parts = LookFigureParts.split(reading.figure)
        return LookLaneChart.Lane(
            name: "Memory Usage", symbol: AppState.Screen.memory.icon, reading: Self.reading(reading, number: parts.number), series: [
                LookLaneChart.Series(name: "Memory", line: reading.line, tone: Theme.Look.memory, format: { ResourceFormat.bytes($0) })
            ], unit: parts.unit, figureStep: .total, alignsTop: true)
    }

    /// Download in step 3 of the pink ramp and Upload in step 4 (`Look.download`, `Look.upload`), each with its arrow, its figure and
    /// its peak under it. `unit` is the rate's own (`MB/s`); the chart's tooltip writes the rate whole.
    static func network(_ model: LookNetworkModel, format: @escaping (Double) -> String) -> [LookLaneChart.Lane] {
        [("Download", "arrow.down", Theme.Look.download, model.down), ("Upload", "arrow.up", Theme.Look.upload, model.up)].map { name, symbol, tone, direction in
            LookLaneChart.Lane(
                name: name, symbol: symbol, reading: direction.reading, series: [
                    LookLaneChart.Series(name: name, line: direction.line, tone: tone, format: format)
                ], unit: direction.unit, figureStep: .total, symbolTone: tone, note: direction.note, alignsTop: true)
        }
    }

    /// The reading with its figure's number alone: the unit goes to the lane, which draws it small after the number.
    private static func reading(_ source: LookReading, number: String?) -> LookReading {
        var reading = source
        reading.figure = number
        return reading
    }
}
