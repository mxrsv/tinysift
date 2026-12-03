import SwiftUI

/// How much room a card keeps between its edge and its content (horizontal × vertical, in `Theme.Space` steps). The card owns this
/// padding; a call site names a kind instead of typing the numbers.
enum LookCardKind {
    /// A card that is read, with a title and a figure: 20 × 8.
    case reading
    /// A page's own card: 20 × 16.
    case page
    /// A small card or band: 16 × 12.
    case compact
    /// A table or a pane that pads inside itself.
    case bare

    var horizontal: CGFloat {
        switch self {
        case .reading, .page: Theme.Space.s5
        case .compact: Theme.Space.s4
        case .bare: 0
        }
    }

    var vertical: CGFloat {
        switch self {
        case .reading: Theme.Space.s2
        case .page: Theme.Space.s4
        case .compact: Theme.Space.s3
        case .bare: 0
        }
    }
}

enum LookCardMetrics {
    /// The height of a card's title line: one step of `Theme.Space`, so a title with or without a chip beside it takes the same row.
    static let titleLine = Theme.Space.s5
}

extension View {
    /// A card that owns its padding: the kind's padding, then `lookCard()`.
    func lookCard(_ kind: LookCardKind) -> some View {
        padding(.horizontal, kind.horizontal).padding(.vertical, kind.vertical).lookCard()
    }
}
