import SwiftUI

// Look v2 pages (mock match, 2026-11-22; S5, S9, S10): the values the mock's tables, summary
// and detail panel draw that no token held. Mock; the
// line numbers below are that file's.
extension Theme.Look {
}

extension Theme.Look {
    /// The menu-bar popover is out of look v2 (section 7) and keeps the older picks: its tabs read this
    /// in `material`, its picked row `popoverPickRow`.
    static func popoverPickNav(_ material: LookMaterial) -> Color { material == .glass ? Glass.pickNavToday : pickNavToday }
    static let popoverPickRow = [pickRowLeadingToday, pickRowTrailingToday]
}

extension Theme.Radius {
    /// Smart Clean's hero tile (mock `.sum.mk .idm.bx`, `border-radius:14px`, :491).
    static let heroTile: CGFloat = 14
    /// A table or list row's fill and focus shape (mock `.tr`, `.sr`, `.ar2.rw`, `.fr`: `border-radius:8px`, :308, :339, :409, :419).
    static let listRow: CGFloat = control
}

extension Theme.LookSize {
    /// A table row that holds a name over a second line (mock `.ar2.rw`, `height:40px`, :409): Applications' rows. A row of one line is
    /// `tableRow` (mock `.tr`, 34, :308).
    static let stackedRow: CGFloat = 40
    /// Between the tiles of `Memory by Application` (mock `.tm`, `gap:2px`, :376).
    static let treemapGap: CGFloat = 2
    /// `Top by CPU`'s row: 32 tall with a 44 pt bar and a 62 pt figure column (mock `.trow`, :373).
    static let topRow: CGFloat = 32, topBar: CGFloat = 44, topFigure: CGFloat = 62
    /// A Smart Clean result row (mock `.scr`, `height:38px`, :386) and its hero's tile (mock `.sum.mk .idm.bx`, 52, :491).
    static let resultRow: CGFloat = 38, heroTile: CGFloat = 52
    /// Storage Explorer's folder rows (mock `.fr`, `height:34px`, :419).
    static let folderRow: CGFloat = 34
    /// A summary's icon-tile in the open (mock `.sum .k`: a 16 pt line, :317) and its detail panel's tile (mock `.ins .hd2 .til`,
    /// 36 pt, radius 9, :398).
    static let summaryCaption: CGFloat = 16, detailTile: CGFloat = 36
    /// A detail panel's fact label column (mock `.kv`, `grid-template-columns:92px`, :402).
    static let factLabelCompact: CGFloat = 92
    /// The actions under a detail panel's facts: 6 apart, 10 under the facts (mock `.acts2`, `gap:6px;margin-top:10px`, :404).
    static let detailActionGap: CGFloat = 6, detailActionTop: CGFloat = 10
    /// The folder outline in a detail panel's 36 pt box (mock `.ins .fld svg`, 30 px, :399), and one row of its parts' legend (mock `.lrow`, 26, :369).
    static let detailGlyph: CGFloat = 30, legendRow: CGFloat = 26
    /// The gap between a summary's icon and its caption, and between a legend dot and its name (mock `.sum .k`, `.lg`, `gap:6px`, :317, :322).
    static let captionGap: CGFloat = 6
    /// Between the two columns of a card's legend (mock `.lg`, `gap:4px 14px`, :321).
    static let legendColumnGap: CGFloat = 14
}

extension Theme.LookSize {
    /// The folder chip beside a page's title (folder-scope mock `.k-chip`: 26 tall, at most 300 wide; its ✕ in an 18 pt circle). Where
    /// the toolbar is short of room it keeps 150, so the path still shows its start and its end.
    static let scopeChip: CGFloat = 26, scopeChipMax: CGFloat = 300, scopeChipMin: CGFloat = 150, scopeChipClear: CGFloat = 18
    /// Storage's `Clean inside this folder` options (folder-scope mock `.k-opt`: 10 pt above and below, the icon 20 pt).
    static let folderOptionInset: CGFloat = 10, folderOptionIcon: CGFloat = 20
}

extension SettingsStyle {
    /// A group's card in look v2 (mock `.form .g`, `padding:2px 14px`, index.html:438) and a row in it (mock `.frow`, `min-height:40px`, :439).
    static let groupInset: CGFloat = 14, groupPadding: CGFloat = 2, groupedRowMinHeight: CGFloat = 40
}
