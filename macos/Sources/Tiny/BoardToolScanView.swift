import SwiftUI

// The body of a tool sheet while its first scan runs (spec 2026-12-13-widget-board, D335). `BoardToolScan` says what it shows.
//
// Public API
//   BoardToolScanView(scan:stop:)   the symbol, what is being read, the figure, a quiet line, the bar and Stop

struct BoardToolScanView: View {
    let scan: BoardToolScan
    let stop: () -> Void

    var body: some View {
        VStack(spacing: Theme.Space.s3) {
            VStack(spacing: Theme.Space.s2) {
                Image(systemName: scan.symbol).font(.icon(.large)).foregroundStyle(Theme.Look.Board.value)
                    .padding(.bottom, Theme.Space.s1)
                Text(scan.title).font(.scaled(.heading, .title)).foregroundStyle(Theme.Look.Board.value).lineLimit(1).mayCutOff()
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                    if let figure = scan.figure {
                        Text(figure).font(Theme.number(.hero)).foregroundStyle(Theme.Look.Board.value)
                    } else {
                        // The figure's height, so nothing moves when the first one comes.
                        Text(verbatim: "0").font(Theme.number(.hero)).hidden().frame(width: 0)
                    }
                    Text(scan.words).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.caption)
                }
                .lineLimit(1)
                Text(scan.detail ?? " ").font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption).numerals().lineLimit(1)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(scan.spoken)
            if let share = scan.share {
                BoardBar(share: share).frame(width: BoardLayout.sheetScanBar)
            }
            BoardSheetButton(title: BoardReview.stop, action: stop).help("Stop the scan").padding(.top, Theme.Space.s1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Theme.Space.s6)
    }
}
