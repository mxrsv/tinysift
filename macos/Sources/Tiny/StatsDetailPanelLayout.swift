import CoreGraphics

/// The detail panel's size and the room a page leaves for it (PO1, SP87; Large Files DP1; Smart Clean's Review RP1). Logic only, so
/// the native checks can read what `View.detailPanel(isOpen:)` pads.
enum StatsDetailPanelLayout {
    static let width: CGFloat = 400
    /// The gap between the panel and the page's edges, and between the panel and the list beside it.
    static let inset: CGFloat = 12

    /// The page's trailing padding: the panel's width and both insets while it is open, nothing otherwise.
    static func pagePadding(isOpen: Bool, width: CGFloat = Self.width) -> CGFloat { isOpen ? width + inset * 2 : 0 }
}
