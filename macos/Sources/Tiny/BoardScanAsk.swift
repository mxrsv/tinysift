import SwiftUI

// The first-scan Full Disk Access popover under Smart Clean's tile (spec 2026-12-13-widget-board, D27, D32; the first-scan draft): the
// question the sidebar window asks in a scan page's body (R7), asked on the board where the scan starts.
//
// Public API
//   BoardScanAskView(ask:close:)   the popover: the question, then `Scan Without It` and `Allow Full Disk Access`, no default key

/// The popover's panel. `Scan Without It` answers the question for good and scans on the board; `Allow Full Disk Access` opens the
/// guide and keeps the scan for the relaunch macOS offers (`ScanAccessAsk`). Both close the popover first.
struct BoardScanAskView: View {
    /// Nil in a scene, whose buttons do nothing.
    var ask: ScanAccessAsk?
    /// Why the scan cannot start now (another operation holds it): `Scan Without It` waits, the guide does not.
    var blockedReason: String?
    var close: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: BoardLayout.Popover.gap) {
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                Text(PermissionKind.fullDiskAccess.title).font(.scaled(.lead, .title)).foregroundStyle(Theme.Look.Board.value)
                    .accessibilityAddTraits(.isHeader)
                Text(PermissionCopy.boardScanAsk).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // Natural widths at the trailing edge, as a macOS popover sets its buttons: two equal halves of the 360 pt panel would cut
            // `Allow Full Disk Access` at larger text sizes.
            HStack(spacing: Theme.Space.s2) {
                BoardPopoverButton(title: PermissionCopy.scanWithoutIt, filled: false) {
                    close()
                    ask?.scanWithout()
                }
                .disabled(blockedReason != nil)
                .help(blockedReason ?? "")
                .accessibilityLabel(PermissionCopy.scanWithoutIt)
                .accessibilityHint(blockedReason ?? PermissionCopy.scanWithoutItHint)
                BoardPopoverButton(title: PermissionCopy.allowFullDisk, filled: true) {
                    close()
                    ask?.allow()
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(BoardLayout.Popover.inset)
        .frame(width: BoardLayout.Popover.width, alignment: .leading)
        .background(Theme.Look.Board.popover)
        .environment(\.colorScheme, .dark)
    }
}

/// A popover button: the sheet's quiet 10% white capsule, or System Blue with a white label. Neither is the default key: the person
/// picks one (R7). The reason popover's buttons take the same face (D150, build line (2)).
struct BoardPopoverButton: View {
    let title: String
    let filled: Bool
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            Text(title).font(.scaled(.body, .value))
                .foregroundStyle(filled && enabled ? Theme.Look.onFill : enabled ? Theme.Look.Board.value : Theme.Look.Board.caption).lineLimit(1)
                .fixedSize()
                .padding(.horizontal, Theme.Space.s3)
                .frame(height: BoardLayout.sheetButton)
                .background(fill, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.handPlain)
        .onHover { hovering = $0 }
    }

    private var fill: Color {
        // An off blue button takes the quiet face: blue reads as a press that runs (the reason popover's held retry).
        if filled && enabled { return Theme.Look.Board.action }
        if filled { return Theme.Look.Board.button }
        return hovering && enabled ? Theme.Look.Board.buttonHover : Theme.Look.Board.button
    }
}
