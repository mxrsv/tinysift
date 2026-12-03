import AppKit
import SwiftUI

// Look v2's group header band for Large Files (LV-L2, LV-L3, section 5 Large Files details), Look v2 mock
// `.lgg>.lgh`: a band one background step above its card,
// so a group reads apart from its rows without a line (FE-SP5). The group's title and its own line, `Largest first`, what is picked in
// the action blue (LV-C3: what Move to Trash takes), the group's total, then a slot for `Pick all` / `Clear`. The figures sit in columns
// of fixed width, so a pick or a longer total never moves the title or the button (FE-L1). No reason is lifted from a row into it (LV-L3).
//
// Public API
//   LookGroupBand(title:total:action:)   the band; `note`, `picked`, `order` and `compact` (the details panel is open: the order and the
//                                        note step aside so the figures and the button keep their place)
//   LookGroupBand(title:logo:action:)    the lean band of a narrow list (the Browsers page's browser over its profiles, mock
//                                        `extra.css` `.bh`): a logo before the title and the action at the end, no figure columns

struct LookGroupBand<Action: View>: View {
    let title: String
    /// The group's own line: "500 MB or more, untouched for 90 days".
    var note: String?
    /// How the rows are ordered.
    var order = "Largest first"
    /// What is picked in this group: "1.2 GB picked"; nil when nothing is.
    var picked: String?
    /// The group's total, its figure as the list's ("12.4 GB", with `totalMark` for `up to`); nil for a group whose files are listed only (group 5).
    let total: String?
    var totalMark = CleanSizeMark.exact
    var compact = false
    /// The lean band: no order, picked or total column, the action as wide as it is (`init(title:logo:action:)`).
    var lean = false
    /// A logo before the title (an app's icon), at a list's logo size.
    var logo: NSImage?
    @ViewBuilder let action: Action

    var body: some View {
        if lean { leanBand } else { band }
    }

    /// The browser's band over its profiles: its logo and name, then the action (a `Running` chip).
    private var leanBand: some View {
        HStack(spacing: Theme.Space.s3) {
            if let logo {
                Image(nsImage: logo).resizable().interpolation(.high).scaledToFit()
                    .frame(width: Theme.LookSize.logo, height: Theme.LookSize.logo).accessibilityHidden(true)
            }
            Text(title).font(.scaled(.base, .value)).foregroundStyle(Theme.Look.ink).lineLimit(1).truncationMode(.tail)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Theme.Space.s2)
            action.fixedSize()
        }
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: Theme.LookSize.tableRow)
        .lookSurface(.control(.flat), in: RoundedRectangle(cornerRadius: Theme.Radius.control))
        .accessibilityElement(children: .combine)
    }

    private var band: some View {
        HStack(spacing: Theme.Space.s3) {
            HStack(spacing: Theme.Space.s3) {
                Text(title).font(.scaled(.lead, .title)).foregroundStyle(Theme.Look.ink).lineLimit(1).truncationMode(.tail)
                    .layoutPriority(1)
                if let note, !compact {
                    Text(note).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.middle).help(note)
                }
                Spacer(minLength: 0)
                if !compact { Text(order).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1).fixedSize() }
                Text(picked ?? "").font(.scaled(.base, .value)).foregroundStyle(Theme.Look.actionText).numerals()
                    .lineLimit(1).fixedSize().frame(minWidth: Self.pickedColumn, alignment: .trailing)
                MarkedFigureText(total ?? "", mark: totalMark, quiet: Theme.Look.ink3).font(.scaled(.base, .value)).foregroundStyle(Theme.Look.ink2).numerals()
                    .lineLimit(1).fixedSize().frame(minWidth: Self.totalColumn, alignment: .trailing)
                    // The words of a ceiling make the total wide; it keeps its whole width and the title gives way.
                    .fixedSize(horizontal: true, vertical: false)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([title, compact ? nil : note].compactMap { $0 }.joined(separator: ", "))
            .accessibilityValue([total.map { [totalMark.spokenLead, $0].filter { !$0.isEmpty }.joined(separator: " ") }, picked].compactMap { $0 }.joined(separator: ", "))
            .accessibilityAddTraits(.isHeader)
            action.frame(width: Self.actionColumn, alignment: .trailing)
        }
        .padding(.horizontal, Theme.Space.s3)
        .frame(height: LookLargeFilesMetrics.head)
        .lookSurface(.control(.flat), in: RoundedRectangle(cornerRadius: Theme.Radius.control))
    }

    /// The picked figure's, the total's and the button's columns (mock `.lgpk` 96, `.lgtot` 68 and `.lgslot` 96 px).
    static var pickedColumn: CGFloat { 96 }
    static var totalColumn: CGFloat { 68 }
    static var actionColumn: CGFloat { 96 }
}

extension LookGroupBand {
    /// The lean band of a narrow list: a logo, the title and `action` (mock `extra.css` `.bh`).
    init(title: String, logo: NSImage?, @ViewBuilder action: () -> Action) {
        self.init(title: title, total: nil, lean: true, logo: logo, action: action)
    }
}

extension LookGroupBand where Action == EmptyView {
    /// A band with no button (group 5, and groups with no Pick all).
    init(title: String, note: String? = nil, picked: String? = nil, total: String?, totalMark: CleanSizeMark = .exact, compact: Bool = false) {
        self.init(title: title, note: note, picked: picked, total: total, totalMark: totalMark, compact: compact) { EmptyView() }
    }
}
