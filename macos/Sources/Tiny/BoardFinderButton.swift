import AppKit
import SwiftUI

// Show in Finder on every surface (D334): Finder's own face, never words and never a drawn folder.
//
// Public API
//   BoardFinderButton(label:size:action:) the button; its name is its tooltip and what VoiceOver says
//   BoardFinderButton.image               Finder's icon, for a control that draws its own button

/// Show in Finder: Finder's icon as macOS draws it, with no circle until the pointer is on it. Menus and Search keep the words.
struct BoardFinderButton: View {
    static let title = "Show in Finder"

    /// What it says it does, where the place it shows has its own name (`Show in Trash`).
    var label = Self.title
    var size = BoardLayout.rowButton
    let action: () -> Void
    @State private var hovering = false

    /// macOS keeps Finder here; Launch Services is not asked, so a second copy of Finder on another disk is never drawn.
    static let image = NSWorkspace.shared.icon(forFile: "/System/Library/CoreServices/Finder.app")

    var body: some View {
        Button(action: action) {
            // The icon carries its own margin, so it fills the button's frame.
            Image(nsImage: Self.image).resizable().interpolation(.high)
                .frame(width: size, height: size)
                .background(hovering ? Theme.Look.Board.buttonHover : .clear, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.handPlain)
        // Beside a line set on its text baseline, the icon's middle meets the middle of the letters.
        .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + Theme.Space.s1 }
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}
