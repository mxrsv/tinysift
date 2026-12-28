import SwiftUI

/// App Caches' line when the last scan left sandboxed apps out (spec 2026-12-25-sandbox-chromium-caches): the warning triangle, the words
/// and the way to include them. No size: nothing was read.
struct SandboxedAppsLineView: View {
    let line: SandboxedAppsLine
    /// Why the button cannot act now: a scan or a clean runs, or a held line waits.
    let locked: String?
    let act: () -> Void

    var body: some View {
        HStack(spacing: BoardLayout.sheetRowSpace) {
            Image(systemName: Severity.warning.symbol).font(.icon(.micro)).foregroundStyle(Theme.Look.Board.warning)
                .frame(width: BoardLayout.glyph).accessibilityHidden(true)
            Text(SandboxedAppsLine.text).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value).lineLimit(1)
            Spacer(minLength: Theme.Space.s3)
            BoardRowButton(title: line.button, action: act)
                .disabled(locked != nil).opacity(locked != nil ? Theme.Look.Board.dimmed : 1).help(locked ?? "")
        }
        .padding(.leading, BoardLayout.sheetRowInset + BoardLayout.sheetTick + BoardLayout.sheetRowSpace).padding(.trailing, BoardLayout.sheetRowInset)
        .frame(minHeight: BoardLayout.sheetItemRow)
        .accessibilityElement(children: .contain)
    }
}
