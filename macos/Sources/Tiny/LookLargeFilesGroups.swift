import SwiftUI
import TinyEngine

// The Large Files list's sizes and copy (RM9: Smart Clean's table frame; the pictures at the row-mark size, replacing DS85's
// larger ones; DS88 for the owning app's action on a group 5 row).
//
// Public API
//   LookLargeFilesMetrics               this page's row and picture sizes
//   LookLargeFilesCopy.openSymbol       the symbol of the owning app's action on a group 5 row

/// This page's sizes (RM9): a Smart Clean result row, its pictures at the row-mark size, a group's row inside the table.
enum LookLargeFilesMetrics {
    static var row: CGFloat { Theme.LookSize.resultRow }
    /// Between a row's name and its reason.
    static let nameGap: CGFloat = 0
    /// A group's row inside the table (mock `.tgh`, 32).
    static let head: CGFloat = 32
    static let pick: CGFloat = 16
    /// The picture column: the row mark's width, so every name starts at the same inset as on Smart Clean.
    static var column: CGFloat { Theme.LookSize.rowMark }
    static var logo: CGFloat { Theme.LookSize.rowMark }
    /// A video's frame fitted in the column at the old frame's 52 by 32.
    static var video: CGSize { CGSize(width: Theme.LookSize.rowMark, height: (Theme.LookSize.rowMark * 32 / 52).rounded()) }
    /// Group 5's owning app at the picture's lower right, hanging past its edge.
    static let mark: CGFloat = 10
    static let markOffset = CGSize(width: 3, height: 3)
    /// The card-coloured edge that parts the mark from the picture under it.
    static let markRing: CGFloat = 1
}

enum LookLargeFilesCopy {
    /// The owning app's action on a group 5 row (DS88).
    static let openSymbol = "arrow.up.forward.app"
}
