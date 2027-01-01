import CoreGraphics
import Foundation

// The Monitor tab drawn in grains (spec 2026-12-13-widget-board, D362): what a chart's grains are and where they stand. Logic only;
// `GrainChart.swift` draws them.
//
// Public API
//   MonitorGrainsSwitch     on in development and canary builds only
//   GrainTone               which reading a mark belongs to: colour stands on charts, bars and dots alone
//   GrainField(line:...)    how many grains stand in each column
//   GrainGrid(size:pitch:)  how many columns and rows a place holds, and where a grain stands in it
//   GrainDots(on:of:)       a count's row of dots, and what does not fit it

/// Whether the Monitor tab takes its grains and its tiles' own popovers: on in development and canary builds, where the Develop menu turns it
/// off and on; off in a release until the owner says it is on. Checks set `override`.
enum MonitorGrainsSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.monitorGrains) }
}

enum GrainTone: Equatable, Sendable {
    case cpu, memory, battery, network, heat, ports
    /// Sessions, which have no colour of their own.
    case plain
    /// What needs a look: a limit or a battery running low, a hot Mac.
    case warning
    /// The second line of a chart (Network's upload).
    case quiet
}

/// A line as columns of grains: one more grain for each step of the scale, from the floor up.
struct GrainField: Equatable {
    /// Grains per column; nil where nothing was recorded, which is not the single grain of a reading at zero.
    let heights: [Int?]
    let rows: Int

    var isEmpty: Bool { heights.allSatisfy { $0 == nil } }

    /// Each column stands for its share of the drawn span and takes the highest reading in it, so a short peak is kept. A column between two
    /// samples of one run takes the line between them; one inside a gap stays empty.
    init(line: LookLine, columns: Int, rows: Int) {
        self.rows = max(rows, 0)
        guard columns > 0, rows > 0 else {
            heights = []
            return
        }
        var peaks = [Double?](repeating: nil, count: columns)
        func keep(_ column: Int, _ y: Double) { peaks[column] = max(peaks[column] ?? 0, y) }
        func column(_ x: Double) -> Int { min(max(Int(x * Double(columns)), 0), columns - 1) }
        for run in line.runs {
            for point in run { keep(column(point.x), point.y) }
            for (from, to) in zip(run, run.dropFirst()) where to.x > from.x {
                let first = column(from.x) + 1, last = column(to.x)
                guard first < last else { continue }
                for between in first..<last {
                    let x = (Double(between) + 0.5) / Double(columns)
                    keep(between, from.y + (to.y - from.y) * (x - from.x) / (to.x - from.x))
                }
            }
        }
        // The window slides off its oldest reading before the next one: an empty first column beside a filled one is that step, not a gap,
        // and would stand the chart off the figure's edge.
        if columns > 1, peaks[0] == nil { peaks[0] = peaks[1] }
        heights = peaks.map { peak in peak.map { min(max(Int(($0 * Double(rows)).rounded()), 1), rows) } }
    }

    /// Which of the four shades a grain takes, 0 the brightest: a column fades from its own top down, so a low one is as bright as a high one.
    static let shades = 4

    func shade(row: Int, height: Int) -> Int {
        guard rows > 0 else { return 0 }
        return min((height - 1 - row) * Self.shades / rows, Self.shades - 1)
    }

    /// The few loose grains over the newest columns, by column and row: where the next reading lands. None over a column too high for one.
    var loose: [(column: Int, row: Int)] {
        let rises = [1, 3, 2]
        return rises.enumerated().compactMap { index, rise in
            let column = heights.count - rises.count + index
            guard column >= 0, let height = heights[column], height + rise < rows else { return nil }
            return (column, height + rise)
        }
    }
}

/// The columns and rows a place holds, spread so the first and the last column stand on its edges.
struct GrainGrid: Equatable {
    /// A grain's width as a share of the step between two.
    static let grain: CGFloat = 0.7

    let size: CGSize
    let columns: Int
    let rows: Int
    let diameter: CGFloat

    init(size: CGSize, pitch: CGFloat) {
        self.size = size
        diameter = pitch * Self.grain
        guard pitch > 0, size.width >= diameter, size.height >= diameter else {
            columns = 0
            rows = 0
            return
        }
        columns = Int((size.width - diameter) / pitch) + 1
        rows = Int((size.height - diameter) / pitch) + 1
    }

    /// Row 0 stands on the floor, or under the ceiling when the grains hang from it.
    func frame(column: Int, row: Int, hangs: Bool = false) -> CGRect {
        let across = columns > 1 ? (size.width - diameter) / CGFloat(columns - 1) : 0
        let up = rows > 1 ? (size.height - diameter) / CGFloat(rows - 1) : 0
        let y = hangs ? CGFloat(row) * up : size.height - diameter - CGFloat(row) * up
        return CGRect(x: CGFloat(column) * across, y: y, width: diameter, height: diameter)
    }
}

/// A count as dots, the first `on` of them lit. A count past `most` says how many more in words: a row that stops short would lie.
struct GrainDots: Equatable {
    static let most = 8

    let on: Int
    let of: Int

    init(on: Int, of: Int) {
        self.of = max(of, 0)
        self.on = min(max(on, 0), self.of)
    }

    var shown: Int { min(of, Self.most) }
    var lit: Int { min(on, shown) }
    var more: String? { of > shown ? "+\(of - shown)" : nil }
}
