import SwiftUI

// The Smart Clean sheet's own blocks while a scan runs (spec 2026-12-13-widget-board, D280, D281). `SmartCleanScanList` says what the list holds.
//
// Public API
//   SmartCleanScanListView   the figure so far, the white bar with its place and count, then every group
//   SmartCleanRescanLine     over the last scan's groups while the next one runs: its place, count and bar

struct SmartCleanScanListView: View {
    let list: SmartCleanScanList
    /// Nil before core's first count.
    let line: SmartCleanScanLine?
    let share: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Theme.Space.s2) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                    if let figure = list.figure {
                        Text(figure).font(Theme.number(.figure)).foregroundStyle(Theme.Look.Board.value).lineLimit(1)
                            .accessibilityLabel(CleanSizeMark.spoken(written: figure))
                        quiet(SmartCleanScanList.foundSoFar)
                    } else {
                        // The figure's height, so the list does not move when the first one comes.
                        Text(verbatim: "0").font(Theme.number(.figure)).hidden().frame(width: 0)
                        quiet(SmartCleanScanList.nothingYet)
                    }
                }
                BoardBar(share: share)
                SmartCleanScanWords(lead: lead, count: line?.count)
            }
            .padding(.vertical, Theme.Space.s1)
            .accessibilityElement(children: .combine)
            VStack(spacing: 0) {
                ForEach(list.rows) { row in SmartCleanScanRow(row: row).id(row.id) }
            }
            .padding(.top, Theme.Space.s2)
        }
    }

    /// `Checking node_modules`; once every place is read core only measures what open apps hold, and says so itself.
    private var lead: String {
        guard let place = line?.place else { return BoardTileContent.scanning }
        return list.currentID == nil ? place : "Checking \(place)"
    }

    private func quiet(_ text: String) -> some View {
        Text(text).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
    }
}

/// What is being checked, and `25 of 58 places` at the end.
private struct SmartCleanScanWords: View {
    let lead: String
    let count: String?

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            Text(lead).lineLimit(1).mayCutOff()
            Spacer(minLength: Theme.Space.s3)
            if let count { Text(count).numerals().lineLimit(1).fixedSize() }
        }
        .font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption)
    }
}

/// One group: its mark, symbol, name and where it stands. Nothing on it takes a click.
private struct SmartCleanScanRow: View {
    let row: SmartCleanScanList.Row

    private var waits: Bool { row.state == .waiting }
    private var current: Bool { row.state == .scanning }

    private var figure: Bool {
        if case .found = row.state { return true }
        return false
    }

    var body: some View {
        HStack(spacing: BoardLayout.sheetRowSpace) {
            mark.frame(width: BoardLayout.sheetTick, height: BoardLayout.sheetTick)
            Image(systemName: row.symbol).font(.icon(.small)).foregroundStyle(waits ? Theme.Look.Board.caption : Theme.Look.Board.value)
                .frame(width: BoardLayout.glyph, height: BoardLayout.glyph)
            Text(row.name).font(.scaled(.body, waits ? .text : .value))
                .foregroundStyle(waits ? Theme.Look.Board.caption : Theme.Look.Board.value).lineLimit(1)
            Spacer(minLength: Theme.Space.s3)
            if let words = row.words {
                Text(words).font(.scaled(.body, figure ? .value : .text)).numerals()
                    .foregroundStyle(figure ? Theme.Look.Board.value : current ? Theme.Look.Board.label : Theme.Look.Board.caption)
                    .lineLimit(1).fixedSize()
            }
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .frame(height: BoardLayout.sheetItemRow)
        .background(current ? Theme.Look.Board.row : .clear, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.spoken)
    }

    @ViewBuilder private var mark: some View {
        switch row.state {
        case .waiting: symbol("circle.dotted", Theme.Look.Board.caption)
        case .scanning: SmartCleanScanSpinner()
        case .partly(let done, let total): SmartCleanScanRing(share: Double(done) / Double(max(total, 1)))
        case .found: symbol("checkmark.circle.fill", Theme.Look.Board.value)
        case .nothing, .checked: symbol("checkmark", Theme.Look.Board.caption)
        }
    }

    private func symbol(_ name: String, _ color: Color) -> some View {
        Image(systemName: name).font(.icon(.small, .value)).foregroundStyle(color)
    }
}

/// The turning mark of what is being checked now; under Reduce Motion a still quarter ring.
private struct SmartCleanScanSpinner: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            SmartCleanScanRing(share: 0.25)
        } else {
            ProgressView().progressViewStyle(.circular).controlSize(.mini)
        }
    }
}

/// A still ring filled to `share`.
private struct SmartCleanScanRing: View {
    let share: Double

    var body: some View {
        let inset = BoardLayout.ringLine / 2
        ZStack {
            Circle().inset(by: inset).stroke(Theme.Look.Board.tileTrack, lineWidth: BoardLayout.ringLine)
            Circle().inset(by: inset).trim(from: 0, to: min(max(share, 0), 1))
                .stroke(Theme.Look.Board.value, style: StrokeStyle(lineWidth: BoardLayout.ringLine, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: BoardLayout.glyph, height: BoardLayout.glyph)
    }
}

/// D281: the last scan's groups stay, dimmed and locked, under this line until the next scan ends.
struct SmartCleanRescanLine: View {
    let line: SmartCleanScanLine
    let share: Double

    var body: some View {
        HStack(spacing: BoardLayout.sheetRowSpace) {
            SmartCleanScanSpinner().frame(width: BoardLayout.sheetTick, height: BoardLayout.sheetTick)
            VStack(alignment: .leading, spacing: Theme.Space.s2) {
                SmartCleanScanWords(lead: ([SmartCleanScanList.scanningAgain, line.place].compactMap { $0 }).joined(separator: " · "), count: line.count)
                BoardBar(share: share)
            }
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .padding(.vertical, Theme.Space.s2)
        .background(Theme.Look.Board.row, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
        .padding(.horizontal, BoardLayout.sheetInset).padding(.bottom, Theme.Space.s3)
        .accessibilityElement(children: .combine)
    }
}
