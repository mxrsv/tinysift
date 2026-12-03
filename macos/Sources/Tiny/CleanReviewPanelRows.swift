import AVFoundation
import SwiftUI

// The rows of Smart Clean's Review panel (RP5–RP8, RP10): a section's head, an item, a Trash item
// and the neutral checkbox they share. A row is a click target, not a focus stop: the panel keeps keyboard focus, so ↑↓, Space and
// Return always reach it (RP14), and the focused row is a tint.

/// The checkbox in the neutral primary (DESIGN.md, Clean screens): a filled check, a dash when partly ticked, an empty muted square.
struct CleanReviewTick: View {
    let mark: ListCheck
    var locked = false
    @Environment(\.cleanReviewStyle) private var style

    var body: some View {
        if style == .look {
            // The new look's tick box (NL-U50), dimmed as the table's while ticks are locked.
            LookTickBox(mark: mark.lookMark).opacity(locked ? CleanReviewLookLayout.lockedOpacity : 1)
        } else {
            // The older panel: the same tick box, held to the older glyph's column.
            LookTickBox(mark: mark.lookMark).opacity(locked ? CleanReviewLookLayout.lockedOpacity : 1)
                .frame(width: ListMetrics.check, height: ListMetrics.check).accessibilityHidden(true)
        }
    }

    static func spoken(_ mark: ListCheck) -> String {
        switch mark {
        case .on: "ticked"
        case .mixed: "partly ticked"
        case .off: "not ticked"
        }
    }
}

/// A section of a card with several categories (RP5): the three-state tick-all, the plain name and its amount. A held or report-only
/// section has no tick (RP8).
struct CleanReviewSectionHeader: View {
    let section: CleanReviewPanelModel.Section
    let mark: ListCheck
    let lock: String?
    let toggle: () -> Void
    @State private var hovering = false
    @Environment(\.cleanReviewStyle) private var style

    private var tickable: Bool { section.kind == .tickable }

    var body: some View {
        head
            .padding(.top, Theme.Space.s1)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { if tickable, lock == nil { toggle() } }
        .modifier(HandWhen(on: tickable && lock == nil))
        .help(tickable ? lock ?? "" : "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(section.name), \(section.amount)")
        .accessibilityValue(tickable ? CleanReviewTick.spoken(mark) : "")
        .accessibilityAddTraits(tickable ? [.isHeader, .isToggle] : .isHeader)
        .accessibilityAction(.default) { if tickable, lock == nil { toggle() } }
    }

    @ViewBuilder private var head: some View {
        let lit = tickable && hovering && lock == nil
        if style == .look {
            // The mock's `.psec`: the name in bold, its amount quieter.
            HStack(spacing: CleanReviewRowView.gap) {
                tick
                Text(verbatim: section.name).font(.scaled(.body, .title)).foregroundStyle(Theme.Look.ink).lineLimit(1)
                Spacer(minLength: Theme.Space.s2)
                Text(verbatim: section.amount).font(.scaled(.body)).foregroundStyle(Theme.Look.ink2).numerals().lineLimit(1)
            }
            .padding(.horizontal, Theme.Space.s2).frame(height: CleanReviewLookLayout.sectionHeight)
            .background(lit ? Theme.Look.hover : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
        } else {
            HStack(spacing: CleanReviewRowView.gap) {
                tick
                Text(verbatim: section.name).lineLimit(1)
                Spacer(minLength: Theme.Space.s2)
                Text(verbatim: section.amount).numerals().lineLimit(1)
            }
            .font(.scaled(.caption, weight: .semibold)).foregroundStyle(Theme.textMuted)
            .padding(.horizontal, Theme.Space.s2).frame(height: 34)
            .background(lit ? Theme.Soft.hover : .clear, in: RoundedRectangle(cornerRadius: CleanReviewLookLayout.todaySectionRadius))
        }
    }

    @ViewBuilder private var tick: some View {
        if tickable { CleanReviewTick(mark: mark, locked: lock != nil) } else { Color.clear.frame(width: style.checkColumn, height: 1) }
    }
}

/// One item (RP6, RP7): the checkbox, an icon the user recognises, the name cut at its end, the fact then the folder, the size, and Show
/// in Finder on hover. A Kept item and the rows of a held or report-only section have no checkbox.
struct CleanReviewRowView: View {
    static let checkColumn = ListMetrics.check
    static let iconSide: CGFloat = 32
    static let gap: CGFloat = 10
    /// Between a row's name and its line.
    static let lineGap: CGFloat = 1
    static let minHeight: CGFloat = 48
    /// The hit area of a row's icon button.
    static let actionSide: CGFloat = 26
    static let keepTitle = "Always keep…"
    /// Where a section's name and its sentence start: after the checkbox column, inside the row's padding.
    static let nameInset = Theme.Space.s2 + checkColumn + gap

    let row: CleanReviewPanelModel.Row
    let ticked: Bool
    let lock: String?
    let focused: Bool
    /// UR-M1: `Always keep…`, in the new look; nil offers none.
    var keep: CleanReviewKeep?
    let click: () -> Void
    @State private var hovering = false
    @Environment(\.cleanReviewStyle) private var style
    @Environment(\.cleanReviewPreviewedRow) private var previewed
    @Environment(\.cleanReviewRowMenu) private var rowMenu

    /// Under the pointer, on the keyboard's row, or (scenes) the row a scene draws as hovered, since an offscreen render has no pointer.
    private var showsActions: Bool { hovering || focused || previewed == row.id }

    var body: some View {
        HStack(spacing: Self.gap) {
            if row.showsCheckbox {
                CleanReviewTick(mark: ticked ? .on : .off, locked: lock != nil).help(lock ?? "")
            } else {
                // A row without a checkbox keeps the column, so names line up.
                Color.clear.frame(width: style.checkColumn, height: 1)
            }
            CleanReviewRowIcon(icon: row.icon)
            VStack(alignment: .leading, spacing: CleanReviewRowView.lineGap) {
                Text(verbatim: row.name).font(.scaled(.body, weight: .medium)).lineLimit(1).truncationMode(.tail)
                    .foregroundStyle(row.showsCheckbox && !ticked ? style.secondary : style.ink)
                line
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // The new look shows Show in Finder before the size and only under the pointer, so sizes line up with the section's amount.
            if style == .look { actions }
            Text(verbatim: row.size).font(.scaled(.body, weight: ticked ? .semibold : .medium)).numerals().lineLimit(1).fixedSize()
                .foregroundStyle(row.showsCheckbox && !ticked ? style.secondary : style.ink)
            if style == .today { reveal(reserving: true) }
        }
        .padding(.horizontal, Theme.Space.s2).padding(.vertical, Theme.Space.s1).frame(minHeight: style.rowHeight)
        .background(focused ? style.focus : hovering ? style.hover : .clear, in: RoundedRectangle(cornerRadius: style.rowRadius))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: click)
        .modifier(HandWhen(on: row.showsCheckbox && lock == nil))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([row.name, row.line, row.size].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityValue(row.showsCheckbox ? CleanReviewTick.spoken(ticked ? .on : .off) : "")
        .accessibilityAddTraits(row.showsCheckbox ? .isToggle : [])
        .accessibilityAction(.default, click)
        .accessibilityAction(named: "Show in Finder") { if let path = Finder.existing(row.path) { Finder.reveal(path) } }
        .modifier(KeepActions(keep: style == .look ? keep : nil, path: rowMenu ? row.path : nil))
    }

    /// The row's icon buttons (the mock's `.act`): `Always keep…` and Show in Finder, together, under the pointer or on the keyboard's row.
    @ViewBuilder private var actions: some View {
        if showsActions {
            HStack(spacing: 0) {
                if let keep { keepButton(keep) }
                reveal(reserving: false)
            }
        }
    }

    /// A refusal shows the button off, with the app's own reason as its tooltip.
    private func keepButton(_ keep: CleanReviewKeep) -> some View {
        var reason: String?
        if case .blocked(let why) = keep.offer { reason = why }
        return Image(systemName: "lock").font(.icon(.small)).foregroundStyle(keep.enabled ? style.reveal : Theme.Look.iconOff)
            .frame(width: Self.actionSide, height: Self.actionSide).contentShape(Rectangle())
            .onTapGesture { if keep.enabled { keep.open() } }
            .modifier(HandWhen(on: keep.enabled))
            .help(reason ?? Self.keepTitle).accessibilityHidden(true)
    }

    /// The fact first, then the folder. The model already cut the folder in its middle; when the row is narrower still, only its last
    /// component shows, and when even that does not fit the folder is left out: a name is never cut inside (RP6).
    private var line: some View {
        let joined = { (folder: String) in row.fact.isEmpty ? folder : "\(row.fact) · \(folder)" }
        return ViewThatFits(in: .horizontal) {
            if let folder = row.folder {
                Text(verbatim: joined(folder))
                Text(verbatim: joined("…/" + (folder as NSString).lastPathComponent))
            }
            Text(verbatim: row.fact)
        }
        .lineLimit(1)
        .font(.scaled(style.lineStep)).foregroundStyle(style.muted)
    }

    /// Checked under the pointer only, so a row reads nothing from disk until then; a file gone since the scan shows no button (X3).
    /// `reserving`: the button's place stays empty while the pointer is elsewhere (today's column).
    @ViewBuilder private func reveal(reserving: Bool) -> some View {
        if showsActions, let path = Finder.existing(row.path) ?? (previewed == row.id ? row.path : nil) {
            Image(systemName: "folder").font(.icon(.small)).foregroundStyle(style.reveal)
                .frame(width: Self.actionSide, height: Self.actionSide).contentShape(Rectangle())
                .onTapGesture { Finder.reveal(path) }
                .handCursor().help("Show in Finder").accessibilityHidden(true)
        } else if reserving {
            Color.clear.frame(width: Self.actionSide, height: Self.actionSide)
        }
    }
}

/// One of the Trash's largest items (RP10): its icon, its name, when it was added, its size. No checkbox: the Trash empties as a whole.
struct CleanReviewTrashRow: View {
    let item: CleanReviewPanelModel.TrashItem
    let focused: Bool
    let click: () -> Void
    @Environment(\.cleanReviewStyle) private var style

    var body: some View {
        HStack(spacing: CleanReviewRowView.gap) {
            CleanReviewRowIcon(icon: item.icon)
            VStack(alignment: .leading, spacing: CleanReviewRowView.lineGap) {
                Text(verbatim: item.name).font(.scaled(.body, weight: .medium)).lineLimit(1).truncationMode(.tail)
                if let added = item.added { Text(verbatim: added).font(.scaled(style.lineStep)).foregroundStyle(style.muted).lineLimit(1) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: item.size).font(.scaled(.body, weight: .semibold)).numerals().lineLimit(1).fixedSize()
        }
        .padding(.horizontal, Theme.Space.s2).padding(.vertical, Theme.Space.s1).frame(minHeight: style.rowHeight)
        .background(focused ? style.focus : .clear, in: RoundedRectangle(cornerRadius: style.rowRadius))
        .contentShape(Rectangle())
        .onTapGesture(perform: click)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([item.name, item.added, item.size].compactMap { $0 }.joined(separator: ", "))
    }
}

/// The row icon (RP7) in a 32 pt column: a video's Quick Look frame with its length, a photo's thumbnail, the Finder icon, or a quiet
/// symbol for an item with no file. `ItemIcon` loads only while the row is on screen; the length is read then too.
struct CleanReviewRowIcon: View {
    let icon: CleanReviewIcon
    @State private var length: String?
    @Environment(\.cleanReviewStyle) private var style

    var body: some View {
        let side = style.iconSide
        ItemIcon(source: icon.source, size: style == .look ? style.iconSize(icon) : icon.size)
            .overlay(alignment: .bottomTrailing) {
                if let length { LengthPill(text: length, compact: true).padding(-Theme.Space.s1 / 2) }
            }
            .frame(width: side, height: side)
            .task(id: icon.videoPath) {
                guard let path = icon.videoPath else { return }
                length = await VideoLength.shared.text(for: path)
            }
    }
}

/// A video's length from its header (`AVURLAsset`), read off the main actor and kept per path for the session.
actor VideoLength {
    static let shared = VideoLength()
    private var known: [String: String?] = [:]

    func text(for path: String) async -> String? {
        if let hit = known[path] { return hit }
        let asset = AVURLAsset(url: URL(fileURLWithPath: path))
        let seconds = (try? await asset.load(.duration)).map(CMTimeGetSeconds)
        let text = seconds.flatMap { $0.isFinite && $0 > 0 ? LargeFilesCopiesCopy.length(UInt64($0 * 1000)) : nil }
        known[path] = text
        return text
    }
}

/// UR-M1: the context menu's `Always keep…` and its VoiceOver action, on a row that offers it (turned off while the app says why not).
/// On the board's panel (`path` set, D13) the menu is Quick Look, Reveal in Finder, then
/// `Keep…` with what it means (never offered again).
private struct KeepActions: ViewModifier {
    static let boardKeepTitle = "Keep…"
    static let boardKeepMeaning = "Never offered again"
    let keep: CleanReviewKeep?
    var path: String?

    func body(content: Content) -> some View {
        if let path {
            content
                .contextMenu {
                    Button("Quick Look") { QuickLookPanel.shared.show(path) }
                    Button("Reveal in Finder") { if let found = Finder.existing(path) { Finder.reveal(found) } }
                    if let keep {
                        Divider()
                        Button(Self.boardKeepTitle, action: keep.open).disabled(!keep.enabled)
                        Button(Self.boardKeepMeaning) {}.disabled(true)
                    }
                }
                .accessibilityAction(named: Self.boardKeepTitle) { if keep?.enabled == true { keep?.open() } }
        } else if let keep {
            content
                .contextMenu { Button(CleanReviewRowView.keepTitle, action: keep.open).disabled(!keep.enabled) }
                .accessibilityAction(named: CleanReviewRowView.keepTitle) { if keep.enabled { keep.open() } }
        } else {
            content
        }
    }
}

private struct RowMenuKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// The board's Review panel: a row's right-click menu holds Quick Look and Reveal in Finder beside Keep… (D13).
    var cleanReviewRowMenu: Bool {
        get { self[RowMenuKey.self] }
        set { self[RowMenuKey.self] = newValue }
    }
}

private struct PreviewedRowKey: EnvironmentKey { static let defaultValue: String? = nil }

extension EnvironmentValues {
    /// Scenes only: the id of a row drawn as hovered, so a render shows its icon buttons.
    var cleanReviewPreviewedRow: String? {
        get { self[PreviewedRowKey.self] }
        set { self[PreviewedRowKey.self] = newValue }
    }
}

private struct OpenKeepPathKey: EnvironmentKey { static let defaultValue: (@MainActor (String) -> Void)? = nil }

extension EnvironmentValues {
    /// Set by the page that hosts `.protectionPanels`; nil where nothing does.
    var openKeepPath: (@MainActor (String) -> Void)? {
        get { self[OpenKeepPathKey.self] }
        set { self[OpenKeepPathKey.self] = newValue }
    }
}

private struct KeepDialogClosuresKey: EnvironmentKey { static let defaultValue = 0 }

extension EnvironmentValues {
    /// How often the `Always keep this path?` dialog over the page has closed; the Review panel takes keyboard focus back on each change
    /// (the dialog's own focus target, `ProtectionFocus.keep`, is bound by no row of this page).
    var keepDialogClosures: Int {
        get { self[KeepDialogClosuresKey.self] }
        set { self[KeepDialogClosuresKey.self] = newValue }
    }
}

/// The hand only over what a click changes.
private struct HandWhen: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View {
        if on { content.handCursor() } else { content }
    }
}
