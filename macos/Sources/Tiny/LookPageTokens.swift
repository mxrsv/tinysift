import SwiftUI

// Look v2 pages (mock match, 2026-11-22; S5, S9, S10): the values the mock's tables, summary
// and detail panel draw that no token held. Mock; the
// line numbers below are that file's.
extension Theme.Look {
    /// The menu-bar popover's search is out of look v2 (section 7) and keeps the older picked row.
    static let popoverPickRow = [pickRowLeadingToday, pickRowTrailingToday]
}

extension Theme.Radius {
    /// Smart Clean's hero tile (mock `.sum.mk .idm.bx`, `border-radius:14px`, :491).
    static let heroTile: CGFloat = 14
}

extension Theme.LookSize {
    /// The bar of `Top by CPU`'s rows (mock `.trow`, :373).
    static let topBar: CGFloat = 44
    /// A Smart Clean result row (mock `.scr`, `height:38px`, :386) and its hero's tile (mock `.sum.mk .idm.bx`, 52, :491).
    static let resultRow: CGFloat = 38, heroTile: CGFloat = 52
    /// The gap between a summary's icon and its caption, and between a legend dot and its name (mock `.sum .k`, `.lg`, `gap:6px`, :317, :322).
    static let captionGap: CGFloat = 6
    /// Between the two columns of a card's legend (mock `.lg`, `gap:4px 14px`, :321).
    static let legendColumnGap: CGFloat = 14
}

extension Theme.LookSize {
    /// The folder chip beside a page's title (folder-scope mock `.k-chip`: 26 tall, at most 300 wide; its ✕ in an 18 pt circle). Where
    /// the toolbar is short of room it keeps 150, so the path still shows its start and its end.
    static let scopeChip: CGFloat = 26, scopeChipMax: CGFloat = 300, scopeChipMin: CGFloat = 150, scopeChipClear: CGFloat = 18
}

extension SettingsStyle {
    /// A group's card in look v2 (mock `.form .g`, `padding:2px 14px`, index.html:438) and a row in it (mock `.frow`, `min-height:40px`, :439).
    static let groupInset: CGFloat = 14, groupPadding: CGFloat = 2, groupedRowMinHeight: CGFloat = 40
}
