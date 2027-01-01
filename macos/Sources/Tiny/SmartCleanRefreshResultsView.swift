
import SwiftUI

// MARK: Table

/// The table's sizes (the mock's `.tbl`, `.hd`, `.row`, `.tf`): whole rows, no separators (DS42); the new look's gaps and insets.
enum SmartCleanRefreshTableLayout {
    static let rowHeight: CGFloat = 42
    static let headerHeight: CGFloat = 30
    static let sizeWidth: CGFloat = 66
    /// How far a tick box takes clicks beyond its 14 pt square: a 28 pt target.
    static let tickReach: CGFloat = 7
    /// SC-U80: below this width (Review open beside a 1024 pt window's page) a part-ticked figure shows its part alone, the rows lose
    /// their chevron and the sort control its `Sort by`, so names stay readable.
    static let compactWidth: CGFloat = 360
    static let lockedOpacity = 0.45
}

/// A row's or the header's tick box (`LookTickBox`), taking clicks a little beyond its square; dimmed and inert while ticks are locked.
/// The page (`LookSmartCleanTable`) draws it too.
struct SmartCleanRefreshTick: View {
    let check: ListCheck
    let label: String
    let locked: Bool
    /// Why a locked box cannot change, in the words of whatever holds it.
    var lockedReason = CleanReviewPanelModel.lockedReason
    /// What a click does when it ticks nothing, or ticks more than a closed group would.
    var hint = ""
    let action: () -> Void

    var body: some View {
        LookTickBox(mark: check.tickMark, size: BoardLayout.sheetTick)
            .opacity(locked ? SmartCleanRefreshTableLayout.lockedOpacity : 1)
            .padding(SmartCleanRefreshTableLayout.tickReach)
            .contentShape(Rectangle())
            .statsActivatable(cornerRadius: Theme.Radius.small) { if !locked { action() } }
            .padding(-SmartCleanRefreshTableLayout.tickReach)
            .help(locked ? lockedReason : hint)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityValue(check.spoken)
            .accessibilityHint(locked ? lockedReason : hint)
            // `children: .ignore` drops the ones `statsActivatable` gave, and VoiceOver could not tick the box.
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { if !locked { action() } }
    }
}

extension ListCheck {
    var tickMark: SmartCleanCard.Mark {
        switch self {
        case .on: .on
        case .off: .off
        case .mixed: .mixed
        }
    }

    var spoken: String {
        switch self {
        case .on: "ticked"
        case .off: "not ticked"
        case .mixed: "partly ticked"
        }
    }
}
