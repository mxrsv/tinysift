import Foundation
import TinyEngine

/// The CPU page's content (section 3.4): the usage card, the Breakdown from one list read, the table by CPU with each app's last five
/// minutes, and `Top by CPU`. A logic type.
struct LookCPUModel {
    let usage: LookReading
    let breakdown: LookBreakdown?
    let cores: Int
    let rows: [LookTableRow]
    /// The three apps using the most CPU (NL-F28), as the table ranks them.
    var top: [LookTableRow] { Array(rows.filter { $0.value > 0 }.prefix(Self.topCount)) }

    static let topCount = 3

    /// `listCPU` is the Mac's CPU in the list read the rows come from: the Breakdown's whole, so its parts are one read (NL-F48).
    /// `series` are each row's last five minutes in percent of one core (`ResourceHistory.appCPU`).
    init(usage: FfiSystemUsage?, listCPU: Float?, history: LookHistory, range: LookRange, ranked: [AppGroup], sessions: [AgentSession],
         series: [String: [Double]]) {
        let span = history.drawnSpan(for: range, of: .cpu)
        self.usage = LookOverviewModel.cpu(usage, line: LookOverviewModel.cpuLine(history, span: span))
        cores = Int(usage?.logicalCores ?? 0)
        rows = LookTableRows.byCPU(ranked, sessions: sessions, cores: cores, series: series)
        breakdown = Self.breakdown(rows, listCPU: listCPU)
    }

    /// NL-F26, `[I 36]`: each row's share of the Mac by its kind, from the same read; macOS takes what no row accounts for (DS33); the
    /// parts are scaled down together when they read more than the Mac (`StatsSplit`), so none is negative; Idle is the rest.
    static func breakdown(_ rows: [LookTableRow], listCPU: Float?) -> LookBreakdown? {
        guard let listCPU else { return nil }
        let total = min(max(Double(listCPU), 0), 100)
        let parts = rows.filter { $0.value >= 0 }.map { (category: $0.category, value: $0.value) }
        return LookBreakdown.cpu(StatsSplit(parts: parts, total: total, remainder: .macOS))
    }
}

/// A row of `Top by CPU` (NL-F28): logo, short name, bar, figure. The name keeps its column, wide enough for `Visual Studio Code`, before
/// the bar gives up room down to `barMinimum`, so a name is cut only when the card has no room for it. The view lays the row out with
/// these values; the checks measure names against `nameRoom`.
enum LookTopRow {
    static let spacing = Theme.Space.s3
    static let nameMinimum: CGFloat = 52
    static let nameWidth: CGFloat = 108
    static let barMinimum: CGFloat = 40
    /// `100,0%` in the row's type.
    static let figureWidth: CGFloat = 42

    /// The name's width in a row `width` wide (the card's inner width).
    static func nameRoom(in width: CGFloat) -> CGFloat {
        min(nameWidth, max(nameMinimum, width - Theme.LookSize.rowMark - 3 * spacing - barMinimum - figureWidth))
    }
}
