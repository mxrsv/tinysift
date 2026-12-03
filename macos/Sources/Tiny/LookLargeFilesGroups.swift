import SwiftUI
import TinyEngine

// The Large Files list's sizes and copy (WL-U13; ledger DS85, DS88 in
// mock `dir-large-files.js`, `section`): rows 46 pt with larger pictures (DS85)
// and the owning app's action on a group 5 row (DS88).
//
// Public API
//   LookLargeFilesMetrics               this page's row and picture sizes (DS85, Large Files only)
//   LookLargeFilesCopy.openSymbol       the symbol of the owning app's action on a group 5 row

/// This page's sizes (DS85: Large Files' pictures are larger than a list's 18 pt logo, on this page only; mock `PIC`).
enum LookLargeFilesMetrics {
    static let row: CGFloat = 46
    /// Between a row's name and its reason (mock `.lf-nm`).
    static let nameGap: CGFloat = 1
    static let head: CGFloat = 40
    static let pick: CGFloat = 16
    /// The picture column: as wide as a video frame, so every name starts at the same inset.
    static let column: CGFloat = 52
    static let logo: CGFloat = 30
    static let video = CGSize(width: 52, height: 32)
    /// Group 5's owning app at the picture's lower right, hanging past its edge.
    static let mark: CGFloat = 15
    static let markOffset = CGSize(width: 5, height: 4)
    /// The card-coloured edge that parts the mark from the picture under it.
    static let markRing: CGFloat = 1.5
}

enum LookLargeFilesCopy {
    /// The owning app's action on a group 5 row (DS88).
    static let openSymbol = "arrow.up.forward.app"
}
