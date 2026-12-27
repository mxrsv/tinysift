import SwiftUI

// What a run freed, large, over the disk it freed it on (spec 2026-12-13-widget-board, D297), at the top of the Result sheet.
//
// Public API
//   BoardResultPayoff(result:run:showDisk:)   the freed figure, the run's other figures beside it, the bar and the free space now

struct BoardResultPayoff: View {
    let result: BoardResult
    /// The run it reports: its figure counts up once, the first time the sheet shows it.
    var run: UUID?
    let showDisk: () -> Void
    @State private var startedAt: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.playsEntryMotion) private var playsEntryMotion
    @MainActor private static var counted: UUID?

    /// The count waits for the sheet to rise, then takes `slow`: 0.8 s in all.
    private static let waits = 0.2, lasts = 0.6

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            TimelineView(.animation(minimumInterval: nil, paused: startedAt == nil)) { clock in
                let counted = share(at: clock.date)
                VStack(alignment: .leading, spacing: Theme.Space.s3) {
                    figures(share: counted)
                    if let disk = result.disk { bar(disk, share: counted) }
                }
            }
            if let disk = result.disk { freeRow(disk) }
        }
        .onAppear(perform: count)
        .task(id: startedAt) {
            guard startedAt != nil else { return }
            try? await Task.sleep(for: .seconds(Self.waits + Self.lasts))
            if !Task.isCancelled { startedAt = nil }
        }
    }

    private func count() {
        guard let run, Self.counted != run else { return }
        Self.counted = run
        if BoardMotionSwitch.isOn, playsEntryMotion, !reduceMotion { startedAt = .now }
    }

    private func share(at date: Date) -> Double {
        guard let startedAt else { return 1 }
        let passed = min(max((date.timeIntervalSince(startedAt) - Self.waits) / Self.lasts, 0), 1)
        return 1 - pow(1 - passed, 3)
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

    private func bar(_ disk: BoardResultDisk, share: Double) -> some View {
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
