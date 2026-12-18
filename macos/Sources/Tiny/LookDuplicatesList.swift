
import SwiftUI
import TinyEngine

// MARK: Chips and Select all

struct LookDuplicatesChips: View {
    let page: DuplicatesState

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.s3) {
            LookKindChips(chips: chips, shown: page.kind) { page.show($0) }
                .frame(maxWidth: .infinity, alignment: .leading)
            selectAll
        }
    }

    /// One chip per kind the scan found (mock `CHIPS`), with `· N ticked` while the filter hides ticked groups of that kind.
    private var chips: [LookKindChips<DuplicatesKind>.Chip] {
        page.chips.compactMap { $0 }.map { kind in
            let hidden = page.hiddenTicked(kind)
            return .init(kind: kind, symbol: "", name: kind.chip, fullName: kind.chip, count: page.count(of: kind),
                         hint: hidden > 0 ? DuplicatesCopy.hiddenTicked(hidden) : nil)
        }
    }

    private var selectAll: some View {
        let tick = page.selectAllTick
        return HStack(spacing: Theme.Space.s2) {
            LookTickBox(mark: Self.mark(tick))
            Text(page.selectAllLabel).font(.scaled(.base)).foregroundStyle(Theme.Look.ink2).lineLimit(1)
        }
        .fixedSize()
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: LookToolbarLayout.control)
        .contentShape(Rectangle())
        .statsActivatable(cornerRadius: Theme.Radius.control) { page.toggleSelectAll() }
        .disabled(!page.canEdit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(page.selectAllLabel)
        .accessibilityValue(tick == .on ? "On" : tick == .mixed ? "Some" : "Off")
        .accessibilityAddTraits(.isButton)
    }

    static func mark(_ tick: DuplicatesTick) -> SmartCleanCard.Mark {
        switch tick {
        case .on: .on
        case .mixed: .mixed
        case .off: .off
        }
    }
}

