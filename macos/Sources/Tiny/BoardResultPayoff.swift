import SwiftUI

// What a run freed, large, over the disk it freed it on (spec 2026-12-13-widget-board, D297), at the top of the Result sheet.
//
// Public API
//   BoardResultCount                               the count's start, once per run, and how far it is
//   BoardResultPayoff(result:startedAt:showDisk:)   the freed figure, the run's other figures beside it, the bar and the free space now

/// The count of one run's figure: the first showing of its sheet only. The sheet holds the start, since `ViewThatFits` may build the payoff twice.
@MainActor enum BoardResultCount {
    private static var counted: UUID?
    /// It waits for the sheet to rise, then takes `slow`: 0.8 s in all.
    nonisolated static let waits = 0.2, lasts = 0.6

    /// True the first time `run` asks.
    static func takes(_ run: UUID?) -> Bool {
        guard let run, counted != run else { return false }
        counted = run
        return true
    }

    nonisolated static func share(at date: Date, startedAt: Date?) -> Double {
        guard let startedAt else { return 1 }
        let passed = min(max((date.timeIntervalSince(startedAt) - waits) / lasts, 0), 1)
        return 1 - pow(1 - passed, 3)
    }
}

struct BoardResultPayoff: View {
    let result: BoardResult
    /// When its count began (`BoardResultCount`); nil shows the final figure and bar.
    var startedAt: Date?
    let showDisk: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            TimelineView(.animation(minimumInterval: nil, paused: startedAt == nil)) { clock in
                let counted = BoardResultCount.share(at: clock.date, startedAt: startedAt)
                VStack(alignment: .leading, spacing: Theme.Space.s3) {
                    figures(share: counted)
                    if let disk = result.disk { BoardResultBar(disk: disk, share: counted) }
                }
            }
            if let disk = result.disk { freeRow(disk) }
        }
    }

    private func figures(share: Double) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
            if let lead = result.figures.first {
                // The final figure keeps its room while the count runs in it.
                Text(lead.text).hidden()
                    .overlay(alignment: .leading) { Text(CountUp.text(lead.text, share: share)).fixedSize() }
                    .font(Theme.number(.hero)).foregroundStyle(Theme.Look.Board.cleanable)
                Text(lead.word).font(.scaled(.lead)).foregroundStyle(Theme.Look.Board.caption)
            }
            Spacer(minLength: Theme.Space.s3)
            if result.figures.count > 1 {
                Text(result.figures.dropFirst().map { "\($0.text) \($0.word)" }.joined(separator: " · "))
                    .font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label).numerals()
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(result.spokenFigures)
    }

    private func freeRow(_ disk: BoardResultDisk) -> some View {
        HStack(spacing: Theme.Space.s3) {
            HStack(spacing: Theme.Space.s1) {
                Text(disk.nowLine).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.Board.value)
                if let was = disk.wasLine { Text("· \(was)").font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption) }
            }
            .numerals().lineLimit(1)
            .accessibilityElement(children: .combine)
            Spacer(minLength: Theme.Space.s3)
            BoardSheetButton(title: BoardResult.showDisk, action: showDisk).help("Open the Disk sheet")
        }
    }
}

/// The startup disk after a run: used, freed and free, the freed part filled as far as `share`.
struct BoardResultBar: View {
    let disk: BoardResultDisk
    var share: Double = 1

    var body: some View {
        GeometryReader { geometry in
            let widths = disk.widths(in: geometry.size.width, gap: BoardLayout.segmentGap)
            HStack(spacing: BoardLayout.segmentGap) {
                if widths.used > 0 { Capsule().fill(Theme.Look.Board.value).frame(width: widths.used) }
                if widths.freed > 0 {
                    // The freed part fills its own place, over the free space it becomes.
                    Capsule().fill(Theme.Look.Board.freeDot).frame(width: widths.freed)
                        .overlay(alignment: .leading) { Capsule().fill(Theme.Look.Board.cleanable).frame(width: widths.freed * share) }
                }
                if widths.free > 0 { Capsule().fill(Theme.Look.Board.freeDot).frame(width: widths.free) }
            }
        }
        .frame(height: BoardLayout.resultBar)
        .accessibilityHidden(true)
    }
}
