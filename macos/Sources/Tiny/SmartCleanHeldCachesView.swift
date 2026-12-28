import SwiftUI

/// One open app under a list with nothing else in it (spec 2026-12-25-held-app-caches), where no confirmation can name it: the
/// app, or a spinner while it closes, what it holds and its button.
struct SmartCleanHeldLineView: View {
    let line: SmartCleanHeldCaches.Line
    /// Why no button can act now: a scan, a clean or another line's wait. The working line's Cancel always can.
    let locked: String?
    let act: () -> Void

    var body: some View {
        HStack(spacing: BoardLayout.sheetRowSpace) {
            Group {
                if line.working != nil {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: "macwindow").font(.icon(.small)).foregroundStyle(Theme.Look.Board.caption)
                }
            }
            .frame(width: BoardLayout.glyph).accessibilityHidden(true)
            // An app's name may be any length.
            Text(line.text).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value).lineLimit(1).mayCutOff()
            Spacer(minLength: Theme.Space.s3)
            if let bytes = line.held.bytes {
                Text(CleanCopy.bytes(bytes)).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption).numerals().lineLimit(1).fixedSize()
            }
            if let title = line.button {
                let held = line.working == nil ? locked : nil
                BoardRowButton(title: title, action: act)
                    .disabled(held != nil).opacity(held != nil ? Theme.Look.Board.dimmed : 1)
                    .help(held ?? line.buttonSpoken ?? "").accessibilityLabel(line.buttonSpoken ?? title)
            }
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .frame(minHeight: BoardLayout.sheetItemRow)
        .accessibilityElement(children: .contain)
    }
}

/// One cache nothing can clean safely now, under its group's row (spec 2026-12-25-pnpm-stores-headless-chrome): its name, why, and its size
/// in gray, since no total counts it. Always visible, as a held line is, and nothing to press.
struct SmartCleanLockedLineView: View {
    let line: SmartCleanLockedCaches.Line

    var body: some View {
        HStack(spacing: BoardLayout.sheetRowSpace) {
            Image(systemName: "circle.slash").font(.icon(.small)).foregroundStyle(Theme.Look.Board.caption)
                .frame(width: BoardLayout.glyph).accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                // A store's folder and a drive's name may be any length.
                Text(verbatim: line.name).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value).lineLimit(1).mayCutOff().help(line.name)
                Text(verbatim: line.reason).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1).mayCutOff()
                    .help(line.reason)
            }
            Spacer(minLength: Theme.Space.s3)
            Text(CleanCopy.bytes(line.bytes)).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption).numerals().lineLimit(1).fixedSize()
        }
        .padding(.leading, BoardLayout.sheetRowInset + BoardLayout.sheetTick + BoardLayout.sheetRowSpace).padding(.trailing, BoardReviewItemsList.trail)
        .frame(minHeight: BoardLayout.sheetItemRow)
        .accessibilityElement(children: .combine)
    }
}
