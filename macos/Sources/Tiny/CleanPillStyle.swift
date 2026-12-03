import SwiftUI

/// What removal means, or what state the card is in, in one neutral word.
struct CleanStatusPill: View {
    let text: String
    let tone: CleanCatalog.PillTone

    var body: some View { LookChip(text: text).fixedSize() }
}
