
import SwiftUI
import TinyEngine

/// Duplicates' one move, for the page and the board's sheet: a fresh preview of the ticked copies, the confirmation naming the keepers,
/// then the move. `requestShare` is the same flow for Share Space, with a preview and a confirmation of its own.
@MainActor enum DuplicatesPageActions {
    static func requestMove(_ page: DuplicatesState) {
        page.requestMove { copy, previewID in
            ConfirmDialog.confirmMove(copy, unavailable: { page.finishConfirmation(false, previewId: previewID) }) { confirmed in
                page.finishConfirmation(confirmed, previewId: previewID)
            }
        }
    }

    static func requestShare(_ page: DuplicatesState) {
        page.requestShare { copy, previewID in
            ConfirmDialog.confirmMove(copy, unavailable: { page.finishShareConfirmation(false, previewId: previewID) }) { confirmed in
                page.finishShareConfirmation(confirmed, previewId: previewID)
            }
        }
    }
}

/// The sizes the mock fixes that no token holds (mock `stage.css`, 1 px = 1 pt).
enum DuplicatesMetrics {
    /// A group's row (mock `.row`, 52) and its columns: the tick, the file icon, `N files`, the bar, the figure, the chevron.
    static let row: CGFloat = 52, tickColumn: CGFloat = 22, icon: CGFloat = 24, filesColumn: CGFloat = 64, barColumn: CGFloat = 76,
               figureColumn: CGFloat = 84, chevronColumn: CGFloat = 20
    /// The folded line's height (mock `.mini`, 48).
    static let foldedLine: CGFloat = 48
    /// The strip under the hero (mock `.meter`, 10).
    static let strip: CGFloat = 10
    /// A copy's row in the modal (mock `.mrow`, 38) and its radio (16).
    static let copyRow: CGFloat = 38, radio: CGFloat = 16
}
