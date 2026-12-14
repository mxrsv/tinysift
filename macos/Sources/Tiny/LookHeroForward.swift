import SwiftUI

// What a Clean page's hero row shares (visual-axis fixes, 2026-12-05): the one neutral forward button at the right end of the hero row,
// and the disk-space blue steps of the hero strip. Storage's folder level and Large Files draw them.
//
// Public API
//   LookHeroForwardButton(title:symbol:enabled:help:tile:folded:action:)   near-white fill, dark label, 36 pt (the folded line's 28):
//                                                              the page's one forward action; `tile` sets its glyph in the page's tile
//   (LookSteps.Tones.diskSpace, in LookSteps.swift)                                  the hero strip's blue steps (a row's own small bar stays grey)

/// The forward button of a hero row (DESIGN.md "Primary is neutral"): `Theme.accentFill` with `Theme.accentInk`, never the action blue.
struct LookHeroForwardButton: View {
    let title: String
    let symbol: String
    var enabled = true
    var help: String?
    /// The page's tile tone: the glyph sits in the sidebar's tile, filled (DESIGN.md "The Projects and Duplicates forward buttons").
    var tile: Color?
    /// On the folded line: the toolbar's height, a 20 pt tile.
    var folded = false
    let action: () -> Void
    @State private var focusLit = false

    var body: some View {
        LookButtonFace(filled: true, fill: Theme.accentFill, pressedFill: Theme.forwardPressed, ink: Theme.accentInk, lively: true, lit: focusLit, enabled: enabled,
                       height: folded ? LookToolbarLayout.control : LookButtonFace<EmptyView>.forwardHeight, font: .label) {
            HStack(spacing: Theme.Space.s2) {
                if let tile {
                    LookCategoryTile(symbol: symbol + ".fill", size: folded ? LookToolbarLayout.tile : Theme.LookSize.sidebarTile,
                                     radius: Theme.Radius.small + 1, tone: tile)
                        .opacity(enabled ? 1 : Theme.Look.offShare)
                } else {
                    Image(systemName: symbol).font(.icon(.small))
                }
                Text(title).lineLimit(1)
            }
        }
        .modifier(LookActivation<Int>(enabled: enabled, cornerRadius: Theme.Radius.controlFace, offIsButton: true, filledFace: true,
                                      focusLit: $focusLit, action: action))
        .help(help ?? "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityHint(enabled ? "" : help ?? "")
        .fixedSize()
    }
}
