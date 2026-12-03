import SwiftUI

// The folder a page lists (FS7, FS8). Mock,
// `.k-chip`: right of the page's title, the folder symbol, the home-relative path cut in the middle at the chip's widest so its start and
// its end both stay, the full path as tooltip, and an ✕ back to the whole home. The folder is named nowhere else on the page except the
// confirmation.
//
// Public API
//   LookScopeChip(path:clearEnabled:clear:)   the chip; `path` absolute

struct LookScopeChip: View {
    let path: String
    /// Off while a Clean or a move of the folder runs: the page cannot leave it then.
    var clearEnabled = true
    let clear: () -> Void
    @State private var hovering = false

    var body: some View {
        let shown = FolderScopePath.display(path)
        // As wide as the path needs, at most the chip's widest, at least its narrowest: there the path cuts in the middle.
        LookCappedWidth(minWidth: Theme.LookSize.scopeChipMin, maxWidth: Theme.LookSize.scopeChipMax) {
            HStack(spacing: Theme.Space.s1) {
                Image(systemName: "folder").font(.icon(.small, .value)).foregroundStyle(Theme.Look.ink2).accessibilityHidden(true)
                Text(shown).font(.scaled(.caption, .text)).foregroundStyle(Theme.Look.ink).lineLimit(1).truncationMode(.middle)
                    .help(path)
                clearButton
            }
            .padding(.leading, Theme.Space.s2).padding(.trailing, Theme.Space.s1)
            .frame(height: Theme.LookSize.scopeChip)
        }
        // The chip's one edge (mock `.k-chip`, an inset line), in the frame the face fills. Both are circular capsules: a continuous
        // capsule's stroke showed a sliver outside the face at each end.
        .overlay { Capsule(style: .circular).strokeBorder(Theme.Look.hairline).allowsHitTesting(false) }
        .lookSurface(.control(.flat), in: Capsule(style: .circular))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Folder \(shown)")
    }

    private var clearButton: some View {
        Image(systemName: "xmark").font(.icon(.micro, .value)).foregroundStyle(clearEnabled ? Theme.Look.ink2 : Theme.Look.iconOff)
            .frame(width: Theme.LookSize.scopeChipClear, height: Theme.LookSize.scopeChipClear)
            .lookSurface(.control(hovering && clearEnabled ? .lit : .flat), in: Circle())
            .onHover { hovering = $0 }
            .modifier(LookActivation<Int>(enabled: clearEnabled, cornerRadius: Theme.LookSize.scopeChipClear / 2, action: clear))
            .help(FolderScopeCopy.clearHelp)
            .accessibilityLabel(FolderScopeCopy.clearHelp)
            .accessibilityAddTraits(.isButton)
    }
}

/// Its content at the width it needs, never wider than `maxWidth`: a text inside truncates there rather than the view growing to fill
/// what its row offers (a `frame(maxWidth:)` takes all of that). Offered less than `minWidth`, it still asks for that much.
private struct LookCappedWidth: Layout {
    let minWidth: CGFloat
    let maxWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let content = subviews.first else { return .zero }
        let width = max(minWidth, min(proposal.width ?? maxWidth, maxWidth))
        return content.sizeThatFits(ProposedViewSize(width: width, height: proposal.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}
