import SwiftUI

// A group's items inside its row of the board's Review sheet (spec 2026-12-13-widget-board, track A; D80, D81, D85; render "TinySift —
// Review Sheet — App Caches"). `BoardReviewItems` (logic) says what it lists; this file draws it.
//
// Public API
//   BoardReviewItemsList(items:ticked:locked:expanded:tick:)   the items, why some have no tick, and `Show N more` or `Show fewer`;
//                                                              the Trash's five largest and the rest in one line; Project Output's
//                                                              three lines over its folders

/// The items under the group's line. Each item's tick sits under the group's symbol and its size ends where the group's figure does (build
/// line (5)). Keyboard: ↑↓ move between items, Space is Quick Look, Return ticks; the item the keys are on is a tint, never a ring.
struct BoardReviewItemsList: View {
    let items: BoardReviewItems
    let ticked: Set<String>
    let locked: String?
    @Binding var expanded: Bool
    let tick: (BoardReviewItems.Item) -> Void
    var tickPart: (BoardReviewItems.Part) -> Void = { _ in }
    /// Where `Show N more` sits on screen, so `Show fewer` can hold it under the pointer as the rest above it goes.
    var places = BoardReviewPlaces()
    /// `Show N more`'s motion (`base`, none under Reduce Motion).
    var motion: Animation?
    /// `Show fewer` pressed: the sheet holds the line under the pointer while the items above it go.
    var showFewer: () -> Void = {}
    @FocusState private var focused: String?
    /// The item whose `Always keep…` opened the dialog: the keys come back to it when the dialog closes.
    @State private var keepOrigin: String?
    @Environment(\.openKeepPath) private var openKeep
    @Environment(\.keepDialogClosures) private var keepDialogClosures

    /// Where an item's tick starts: under the group's symbol, after the group's tick and its gap.
    static let lead = BoardLayout.sheetRowInset + BoardLayout.sheetTick + BoardLayout.sheetRowSpace
    /// Where an item's name starts, after its own tick; an app's icon stands there first.
    static let name = lead + BoardLayout.glyph + BoardLayout.sheetRowSpace
    /// An app's name's room up to its note, which starts where the group's does, and a file's up to its own, wider one.
    static let appName = BoardLayout.sheetNoteColumn - name - BoardLayout.glyph - 2 * BoardLayout.sheetRowSpace
    static let fileName = BoardLayout.sheetFileNoteColumn - name - BoardLayout.sheetRowSpace
    /// Where an item's size ends: at the group's figure, before the row's open button and its gap.
    static let trail = BoardLayout.sheetRowInset + BoardLayout.rowButton + BoardLayout.sheetRowSpace

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let after = items.after {
                Text("\(Text(CleanCopy.afterCleaningLead).fontWeight(TypeScale.Weight.value.font)) \(after)")
                    .font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.label).fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, Self.lead).padding(.trailing, Self.trail).padding(.vertical, Theme.Space.s2)
            }
            if let trash = items.trash {
                trashList(trash)
            } else {
                ForEach(items.parts) { part in
                    BoardReviewPartRow(part: part, check: part.check(ticked: ticked), locked: locked, focus: $focused, tick: { tickPart(part) })
                }
                let shown = items.shown(expanded: expanded)
                ForEach(shown) { item in
                    BoardReviewItemRow(item: item, cardID: items.cardID, mark: item.mark(ticked), locked: locked,
                                       keep: keep(item),
                                       focus: $focused, tick: { tick(item) })
                }
                notes
                moreLine
            }
        }
        .padding(.vertical, Theme.Space.s1)
        .onKeyPress(.downArrow) { move(1) }
        .onKeyPress(.upArrow) { move(-1) }
        .onChange(of: focused) { _, id in QuickLookPanel.shared.follow(path(of: id)) }
        // The dialog's own focus target is bound by no item here: the keys go back to the item that opened it.
        .onChange(of: keepDialogClosures) { _, _ in
            guard let keepOrigin else { return }
            Task { @MainActor in focused = keepOrigin }
        }
    }

    /// Why a held or report-only item has no tick, and the paths core never offers, once each, as the panel says them.
    @ViewBuilder private var notes: some View {
        ForEach(items.notes(expanded: expanded), id: \.self) { note in
            Text(note).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).fixedSize(horizontal: false, vertical: true)
                .padding(.leading, Self.lead).padding(.trailing, Self.trail).padding(.vertical, Theme.Space.s1)
        }
    }

    /// `Show 38 more · 590 MB` in white with its chevron (D85), then `Show fewer` at the end of the whole list.
    @ViewBuilder private var moreLine: some View {
        if let more = items.more {
            let title = expanded ? items.less : more
            HStack(spacing: Theme.Space.s1) {
                Text(title).font(.scaled(.body, .value)).numerals()
                Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.icon(.micro, .value)).accessibilityHidden(true)
            }
            .foregroundStyle(Theme.Look.Board.value)
            .padding(.vertical, Theme.Space.s1 / 2).padding(.horizontal, Theme.Space.s1)
            .contentShape(Rectangle())
            .statsActivatable(cornerRadius: Theme.Radius.small) {
                if expanded {
                    showFewer()
                    expanded = false
                } else {
                    withAnimation(motion) { expanded = true }
                }
            }
            .padding(.leading, Self.lead - Theme.Space.s1)
            .frame(minHeight: BoardLayout.sheetItemMore, alignment: .leading)
            .boardReviewPlace(BoardReviewPlaces.moreID(items.cardID), in: places)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityAddTraits(.isButton)
        }
    }

    /// The Trash's five largest with when each was added, no tick (it empties whole), then the rest in one line (RP10). Each can be
    /// looked at before Empty Trash deletes it for good: Space is Quick Look, Show in Finder on hover or keyboard focus.
    @ViewBuilder private func trashList(_ trash: CleanReviewPanelModel.TrashContents) -> some View {
        ForEach(trash.largest) { item in
            BoardReviewTrashRow(item: item, focus: $focused)
        }
        if let rest = trash.rest {
            Text([rest, trash.restSize].compactMap { $0 }.joined(separator: " · ")).font(.scaled(.caption))
                .foregroundStyle(Theme.Look.Board.caption).numerals().lineLimit(1)
                .padding(.leading, Self.lead + BoardLayout.glyph + BoardLayout.sheetRowSpace).frame(minHeight: BoardLayout.sheetItemMore)
        }
    }

    /// `Always keep…` where the item offers it and the window hosts the dialog (UR-M1).
    private func keep(_ item: BoardReviewItems.Item) -> CleanReviewKeep? {
        guard let openKeep, item.keep != .none else { return nil }
        return CleanReviewKeep(offer: item.keep) {
            keepOrigin = item.id
            openKeep(item.id)
        }
    }

    // MARK: Keyboard

    private func move(_ step: Int) -> KeyPress.Result {
        let ids = items.trash.map { $0.largest.map(\.id) } ?? items.parts.map(\.id) + items.shown(expanded: expanded).map(\.id)
        guard !ids.isEmpty else { return .ignored }
        let index = focused.flatMap(ids.firstIndex(of:)).map { $0 + step } ?? (step > 0 ? 0 : ids.count - 1)
        focused = ids[min(max(index, 0), ids.count - 1)]
        return .handled
    }

    private func path(of id: String?) -> String? {
        guard let id else { return nil }
        if let trash = items.trash { return trash.largest.first { $0.id == id }?.path }
        return items.items.first { $0.id == id }?.row.path
    }
}

/// One of Project Output's lines (`Merged or idle`, `Not in git`, `Hard to get back`): one tick for all of it, and what the tick takes, where an item has its size.
private struct BoardReviewPartRow: View {
    let part: BoardReviewItems.Part
    let check: ListCheck
    let locked: String?
    var focus: FocusState<String?>.Binding
    let tick: () -> Void
    @State private var hovering = false

    private func press() {
        if locked == nil { tick() }
    }

    var body: some View {
        HStack(spacing: BoardLayout.sheetRowSpace) {
            LookTickBox(mark: check.tickMark, size: BoardLayout.sheetTick)
                .opacity(locked != nil ? SmartCleanRefreshTableLayout.lockedOpacity : 1)
                .frame(width: BoardLayout.glyph)
            Text(part.title).font(.scaled(.body)).foregroundStyle(check == .off ? Theme.Look.Board.label : Theme.Look.Board.value).lineLimit(1)
            Spacer(minLength: Theme.Space.s2)
            Text(verbatim: part.figure).font(.scaled(.body, .value)).numerals().lineLimit(1).fixedSize()
                .foregroundStyle(check == .off ? Theme.Look.Board.caption : Theme.Look.Board.value)
        }
        .padding(.leading, BoardReviewItemsList.lead).padding(.trailing, BoardReviewItemsList.trail)
        .frame(minHeight: BoardLayout.sheetItemRow)
        .background(hovering && focus.wrappedValue != part.id ? Theme.Look.Board.rowHover : .clear)
        .onHover { hovering = $0 }
        .contentShape(Rectangle())
        .help(locked ?? "")
        .statsActivatable(cornerRadius: 0, focusTint: Theme.Look.Board.rowHover, focus: focus, id: part.id, onSpace: press, onReturn: press) {
            focus.wrappedValue = part.id
            press()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(part.title), \(part.figure)")
        .accessibilityValue(check.spoken)
        .accessibilityHint(locked ?? "")
        .accessibilityAddTraits(.isToggle)
        .accessibilityAction(.default, press)
    }
}

/// One item in the sheet's columns (D367): its tick (none for a held, report-only or Kept item), its app's icon in a group that lists apps, the
/// name cut at its end, one quiet line, Show in Finder and `Always keep…` on hover or keyboard focus, the size. The path is the tooltip.
private struct BoardReviewItemRow: View {
    let item: BoardReviewItems.Item
    let cardID: String
    let mark: ListCheck
    let locked: String?
    let keep: CleanReviewKeep?
    var focus: FocusState<String?>.Binding
    let tick: () -> Void
    @State private var hovering = false
    @Environment(\.cleanReviewPreviewedRow) private var previewed

    private var focused: Bool { focus.wrappedValue == item.id }
    /// Under the pointer, on the keyboard's item, or (scenes) the item a scene draws as hovered.
    private var showsActions: Bool { hovering || focused || previewed == item.id }
    /// A tickable item left unticked reads gray, as the group's figure does.
    private var quiet: Bool { item.tickable && mark == .off }

    var body: some View {
        HStack(spacing: BoardLayout.sheetRowSpace) {
            Group {
                if item.tickable {
                    // No focus stop of its own: the row is the stop, and Return ticks it (as the Review panel's rows).
                    LookTickBox(mark: mark == .off ? .off : mark == .on ? .on : .mixed, size: BoardLayout.sheetTick)
                        .opacity(locked != nil ? SmartCleanRefreshTableLayout.lockedOpacity : 1)
                        .tickPress(enabled: locked == nil, keyboard: false, action: tick)
                        .help(locked ?? "")
                        .accessibilityHidden(true)
                } else {
                    Color.clear.frame(height: 1)
                }
            }
            .frame(width: BoardLayout.glyph)
            if let app = item.face.app { appIcon(app) }
            BoardReviewItemWords(name: item.face.title, note: item.face.note, width: item.face.app == nil ? BoardReviewItemsList.fileName : BoardReviewItemsList.appName,
                                 quiet: quiet, warns: item.warns)
                .help([item.face.tip, item.face.note].filter { !$0.isEmpty }.joined(separator: "\n"))
            if showsActions { actions }
            Text(verbatim: item.row.size).font(.scaled(.body, .value)).numerals().lineLimit(1).fixedSize()
                .foregroundStyle(quiet ? Theme.Look.Board.caption : Theme.Look.Board.value)
        }
        .padding(.leading, BoardReviewItemsList.lead).padding(.trailing, BoardReviewItemsList.trail)
        .frame(minHeight: BoardLayout.sheetItemRow)
        // Focus is `statsActivatable`'s tint; the pointer's is this one, so a focused item under the pointer is not tinted twice.
        .background(hovering && !focused ? Theme.Look.Board.rowHover : .clear)
        .onHover { hovering = $0 }
        .statsActivatable(cornerRadius: 0, focusTint: Theme.Look.Board.rowHover, focus: focus, id: item.id,
                          onSpace: quickLook, onReturn: tick) { focus.wrappedValue = item.id }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([item.face.title, item.face.spoken, item.row.size].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityValue(item.tickable ? CleanReviewTick.spoken(mark) : "")
        .accessibilityAddTraits(item.tickable ? .isToggle : [])
        .accessibilityAction(.default) { if item.tickable, locked == nil { tick() } }
        .accessibilityAction(named: "Quick Look") { quickLook() }
        .accessibilityAction(named: "Show in Finder") { reveal() }
        .contextMenu {
            Button("Quick Look", action: quickLook).disabled(item.row.path == nil)
            Button("Show in Finder", action: reveal).disabled(item.row.path == nil)
            if let keep { Button(CleanReviewRowView.keepTitle, action: keep.open).disabled(!keep.enabled) }
        }
        .modifier(KeepAction(keep: keep))
    }

    /// The app's own icon; an app that is not on this Mac has its group's symbol, never another product's icon.
    private func appIcon(_ app: BoardReviewItems.Owner) -> some View {
        Group {
            if let image = BoardOwnerIcon.image(app) {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
            } else {
                Image(systemName: SmartCleanGroupSymbol.of(cardID)).font(.icon(.small)).foregroundStyle(Theme.Look.Board.caption)
            }
        }
        .frame(width: BoardLayout.glyph, height: BoardLayout.glyph).accessibilityHidden(true)
    }

    /// Show in Finder, and `Always keep…` where the item can be kept (off, with the app's reason, while the rules are held).
    private var actions: some View {
        HStack(spacing: Theme.Space.s1) {
            if let keep {
                BoardSheetButton(symbol: "lock", label: CleanReviewRowView.keepTitle, size: BoardLayout.rowButton, action: keep.open)
                    .disabled(!keep.enabled).help(Self.reason(keep) ?? CleanReviewRowView.keepTitle).accessibilityHidden(true)
            }
            // Checked under the pointer only, so a row reads nothing from disk until then; a file gone since the scan shows no button.
            if Finder.existing(item.row.path) != nil || (previewed == item.id && item.row.path != nil) {
                BoardFinderButton(action: reveal).accessibilityHidden(true)
            }
        }
    }

    /// Why `Always keep…` is off now, in the app's words.
    private static func reason(_ keep: CleanReviewKeep) -> String? {
        if case .blocked(let why) = keep.offer { return why }
        return nil
    }

    private func reveal() { if let path = Finder.existing(item.row.path) { Finder.reveal(path) } }

    private func quickLook() {
        guard let path = Finder.existing(item.row.path) else { return }
        QuickLookPanel.shared.show(path)
    }
}

/// One of the Trash's largest: its name, when it was added, its size, and Show in Finder on hover or keyboard focus; no tick.
private struct BoardReviewTrashRow: View {
    let item: CleanReviewPanelModel.TrashItem
    var focus: FocusState<String?>.Binding
    @State private var hovering = false

    private var focused: Bool { focus.wrappedValue == item.id }

    var body: some View {
        HStack(spacing: BoardLayout.sheetRowSpace) {
            Color.clear.frame(width: BoardLayout.glyph, height: 1)
            BoardReviewItemWords(name: item.name, note: item.added ?? "", width: BoardReviewItemsList.fileName).help(item.name)
            if hovering || focused, Finder.existing(item.path) != nil {
                BoardFinderButton(action: reveal).accessibilityHidden(true)
            }
            Text(verbatim: item.size).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.Board.value).numerals().lineLimit(1).fixedSize()
        }
        .padding(.leading, BoardReviewItemsList.lead).padding(.trailing, BoardReviewItemsList.trail)
        .frame(minHeight: BoardLayout.sheetItemRow)
        .background(hovering && !focused ? Theme.Look.Board.rowHover : .clear)
        .onHover { hovering = $0 }
        .statsActivatable(cornerRadius: 0, focusTint: Theme.Look.Board.rowHover, focus: focus, id: item.id, onSpace: quickLook) {
            focus.wrappedValue = item.id
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([item.name, item.added, item.size].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAction(named: "Quick Look", quickLook)
        .accessibilityAction(named: "Show in Finder", reveal)
        .contextMenu {
            Button("Quick Look", action: quickLook)
            Button("Show in Finder", action: reveal)
        }
    }

    private func reveal() { if let path = Finder.existing(item.path) { Finder.reveal(path) } }

    private func quickLook() {
        guard let path = Finder.existing(item.path) else { return }
        QuickLookPanel.shared.show(path)
    }
}

/// An item's name and its quiet line, each in its column.
private struct BoardReviewItemWords: View {
    let name: String
    let note: String
    let width: CGFloat
    var quiet = false
    var warns = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: BoardLayout.sheetRowSpace) {
            Text(verbatim: name).font(.scaled(.body)).foregroundStyle(quiet ? Theme.Look.Board.label : Theme.Look.Board.value)
                .lineLimit(1).mayCutOff().frame(width: width, alignment: .leading)
            Text(verbatim: note).font(.scaled(.caption)).foregroundStyle(warns ? Theme.Look.Board.warning : Theme.Look.Board.caption)
                .lineLimit(1).mayCutOff().frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The icon of the app a cache belongs to, looked up once per run: by the bundle ids its folders name, else by its name where apps are kept.
@MainActor private enum BoardOwnerIcon {
    private static var icons: [BoardReviewItems.Owner: NSImage?] = [:]
    private static let places = ["/Applications", NSHomeDirectory() + "/Applications", "/System/Applications", "/System/Applications/Utilities"]

    static func image(_ app: BoardReviewItems.Owner) -> NSImage? {
        if let kept = icons[app] { return kept }
        let image = find(app)
        icons[app] = .some(image)
        return image
    }

    private static func find(_ app: BoardReviewItems.Owner) -> NSImage? {
        for id in app.bundleIDs {
            if let image = BoardAppIcon.image(id) { return image }
        }
        let path = places.map { "\($0)/\(app.name).app" }.first { FileManager.default.fileExists(atPath: $0) }
        return path.map { InstalledAppIcons.icon(for: $0) }
    }
}

/// `Always keep…` as a VoiceOver action where the item offers it.
private struct KeepAction: ViewModifier {
    let keep: CleanReviewKeep?

    func body(content: Content) -> some View {
        if let keep {
            content.accessibilityAction(named: CleanReviewRowView.keepTitle) { if keep.enabled { keep.open() } }
        } else {
            content
        }
    }
}
