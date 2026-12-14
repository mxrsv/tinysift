import SwiftUI

/// The one rescan control in a page's toolbar (UI review 2026-12-07: Smart Clean drew bare text, Large Files and Duplicates a pill with no
/// symbol, Browsers a pill or an icon by layout). One face everywhere: `↻ Scan Again` at the toolbar's height, ⌘R, and the reason it is held
/// as its tooltip. Storage keeps its own verb (`Measure Again`, `LookMeasureSlot`) on the same face.
struct LookRescanButton: View {
    static let title = "Scan Again"
    static let symbol = "arrow.clockwise"

    /// Why a scan cannot start now; nil when it can.
    var held: String?
    /// The tooltip while the scan can start.
    var help: String = "\(Self.title) (⌘R)"
    let action: () -> Void

    var body: some View {
        LookButton(title: Self.title, leading: Self.symbol, height: LookToolbarLayout.control) { if held == nil { action() } }
            .disabled(held != nil).help(held ?? help)
            .background { LookShortcutButton(title: Self.title, key: KeyboardShortcut("r", modifiers: .command), enabled: held == nil, action: action) }
    }
}
