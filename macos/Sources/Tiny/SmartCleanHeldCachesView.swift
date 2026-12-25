import SwiftUI

/// One held app under its group's row (spec 2026-12-25-held-app-caches): the warning triangle, or a spinner while it closes, the app, what
/// it holds and its button. Always visible, whether the group is open or closed.
struct SmartCleanHeldLineView: View {
    let line: SmartCleanHeldCaches.Line
    /// Why no button can act now: a scan, a clean or another line's wait. The working line's Cancel always can.
    let locked: String?
    let act: () -> Void

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            Group {
                if line.working != nil {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: Severity.warning.symbol).font(.icon(.micro)).foregroundStyle(Theme.Look.Board.warning)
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
        .padding(.leading, BoardLayout.sheetRowInset + LookTickBox.side + Theme.Space.s3).padding(.trailing, BoardLayout.sheetRowInset)
        .frame(minHeight: BoardLayout.sheetItemRow)
        .accessibilityElement(children: .contain)
    }
}
