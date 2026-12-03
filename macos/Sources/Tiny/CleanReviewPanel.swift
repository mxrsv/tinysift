import SwiftUI
import TinyEngine

/// Smart Clean's Review (RP1–RP14): a panel beside the cards, on `StatsDetailPanelFrame`. It only
/// ticks: its ticks are the card's selection, so the card, the round button and Free after Clean follow them, and the round button stays
/// the only Clean (RP2). Every word and figure comes from `CleanReviewPanelModel`; nothing here reaches cleanup. Keyboard: ↑↓ move
/// between rows, Space opens Quick Look, Return ticks, Escape closes (RP14). Focus is a tint, never a ring. Smart Clean's new page sets
/// `cleanReviewStyle` to `look` (SC-U40): the same panel in the new look's card, colours and sizes (`CleanReviewPanelLook.swift`).
/// On Smart Clean's board (R6, R7, D13) `board` names a card or `Selected to clean`: the panel
/// lists its board groups and adds a search field, Sort by and a row menu (Quick Look, Reveal in Finder, Keep…).
struct CleanReviewPanel: View {
    let clean: CleanState
    let cardID: String
    var board: CleanReviewPanelModel.BoardSource?
    let close: () -> Void

    @State private var cache = CleanReviewPanelCache()
    @State private var focusedID: String?
    /// Bumped by a click on a row, so the panel takes keyboard focus back from whatever the click left it on.
    @State private var clicks = 0
    /// The board panel's search field and Sort by (D13).
    @State private var query = ""
    @State private var sort = SmartCleanSort.size
    @Environment(\.reviewHome) private var home
    @Environment(\.cleanReviewStyle) private var style
    @Environment(\.openKeepPath) private var openKeep
    @Environment(\.keepDialogClosures) private var keepDialogClosures

    var body: some View {
        if let model = cache.model(for: clean, cardID: cardID, board: board, home: home) {
            panel(model)
        }
    }

    private func panel(_ model: CleanReviewPanelModel) -> some View {
        let lock = CleanReviewPanelModel.lockReason(clean)
        let ticked = clean.selection
        return frame(model, ticked: ticked, lock: lock)
        .onKeyPress(.downArrow) { move(1, in: model) }
        .onKeyPress(.upArrow) { move(-1, in: model) }
        .onKeyPress(.space) { quickLook(model) }
        .onKeyPress(.return) { tick(model, lock: lock) }
        .onChange(of: focusedID) { _, _ in QuickLookPanel.shared.follow(path(of: focusedID, in: model)) }
        .onChange(of: cardID) { _, _ in
            focusedID = nil
            query = ""
        }
    }

    @ViewBuilder
    private func frame(_ model: CleanReviewPanelModel, ticked: Set<String>, lock: String?) -> some View {
        let refocus = AnyHashable("\(cardID)/\(clicks)/\(keepDialogClosures)")
        if style == .look {
            // The mock's arrangement: the card's figure (and what it counts) at the header's right, the box, the list, the footer tick.
            CleanReviewLookFrame(title: model.name, refocusKey: refocus, onClose: close) {
                familyDot(model)
            } trailing: {
                Text(verbatim: [model.figure, model.count].compactMap { $0 }.joined(separator: " · ")).font(.scaled(.body))
                    .foregroundStyle(Theme.Look.ink2).monospacedDigit().lineLimit(1).fixedSize()
            } content: {
                VStack(alignment: .leading, spacing: Theme.Space.s2) {
                    let facts = model.facts(in: clean)
                    if !facts.isEmpty { CleanReviewLookFacts(facts: facts) }
                    if model.showsTools && model.trash == nil { tools(model) }
                    list(model, ticked: ticked, lock: lock)
                }
                .environment(\.cleanReviewRowMenu, model.showsTools)
                .padding(.horizontal, Theme.Space.s2).padding(.top, Theme.Space.s2)
            } footer: {
                footer(model, ticked: ticked, lock: lock)
            }
        } else {
            StatsDetailPanelFrame(title: model.name, kind: nil, refocusKey: refocus, onClose: close) {
                familyDot(model)
            } content: {
                VStack(alignment: .leading, spacing: Theme.Space.s3) {
                    lead(model)
                    facts(model)
                    list(model, ticked: ticked, lock: lock)
                }
                .frame(maxHeight: .infinity, alignment: .top)
            } actions: {
                footer(model, ticked: ticked, lock: lock)
            }
        }
    }

    private func familyDot(_ model: CleanReviewPanelModel) -> some View {
        Circle().fill(Theme.cleanTone(model.family)).frame(width: 8, height: 8).accessibilityHidden(true)
    }

    // MARK: Header and box

    private func lead(_ model: CleanReviewPanelModel) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: CleanReviewRowView.gap) {
            Text(verbatim: model.figure).font(.scaled(.total, weight: .semibold)).numerals().tracking(-0.3).foregroundStyle(Theme.text)
            if let count = model.count { Text(verbatim: count).font(.scaled(.body)).foregroundStyle(Theme.textMuted) }
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    /// RP4: what removal does, from checked facts; the line that cannot be undone is bold with the system Orange warning icon, its
    /// text not coloured.
    private func facts(_ model: CleanReviewPanelModel) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(model.facts, id: \.self) { fact in
                HStack(alignment: .firstTextBaseline, spacing: CleanReviewRowView.gap) {
                    Image(systemName: fact.symbol).font(.icon(.small, weight: .medium))
                        .foregroundStyle(fact.cannotBeUndone ? Theme.warning.lit : Theme.textMuted).frame(width: 16).accessibilityHidden(true)
                    Text(verbatim: fact.text).font(.scaled(.body, weight: fact.cannotBeUndone ? .semibold : .regular))
                        .foregroundStyle(fact.cannotBeUndone ? Theme.text : Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, Theme.Space.s3).padding(.vertical, Theme.Space.s1 + CleanReviewRowView.lineGap)
            }
        }
        .padding(.vertical, Theme.Space.s1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lookSurface(.card(.well), in: RoundedRectangle(cornerRadius: 10))
    }

    /// The board panel's search field and Sort by, under the box (D13).
    private func tools(_ model: CleanReviewPanelModel) -> some View {
        HStack(spacing: Theme.Space.s2) {
            LookFilterField(text: $query, prompt: "Search \(model.name)")
            Spacer(minLength: 0)
            LookMenuButton(items: SmartCleanSort.allCases.map { step in LookMenuItem(title: step.title, checked: step == sort) { sort = step } },
                           label: "Sort the list", title: sort.title, alignment: .trailing)
                .fixedSize()
        }
    }

    /// The rows shown: on the board, those the search and Sort by leave.
    private func visible(_ model: CleanReviewPanelModel) -> [CleanReviewPanelModel.Section] {
        model.showsTools ? model.sections(matching: query, sort: sort) : model.sections
    }

    // MARK: List

    private func list(_ model: CleanReviewPanelModel, ticked: Set<String>, lock: String?) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if let trash = model.trash {
                        trashList(trash)
                    } else {
                        ForEach(visible(model)) { section in sectionView(section, model: model, ticked: ticked, lock: lock) }
                    }
                }
                .padding(.bottom, Theme.Space.s2)
            }
            .scrollIndicators(.never)
            // Today the rows reach into the frame's padding; the new look's body has none to reach into.
            .padding(.horizontal, style == .look ? 0 : -Theme.Space.s2)
            .onChange(of: focusedID) { _, id in if let id { proxy.scrollTo(id) } }
        }
    }

    @ViewBuilder
    private func sectionView(_ section: CleanReviewPanelModel.Section, model: CleanReviewPanelModel, ticked: Set<String>, lock: String?) -> some View {
        if model.showsSectionHeaders {
            CleanReviewSectionHeader(section: section, mark: model.mark(of: section, ticked: ticked), lock: lock) {
                model.toggle(section, in: clean)
            }
        }
        if let note = section.note {
            Text(verbatim: note).font(.scaled(.caption)).foregroundStyle(style.secondary).fixedSize(horizontal: false, vertical: true)
                .padding(.leading, style.nameInset).padding(.trailing, Theme.Space.s2).padding(.bottom, Theme.Space.s1)
        }
        ForEach(section.rows) { row in
            CleanReviewRowView(row: row, ticked: ticked.contains(row.id), lock: lock,
                               focused: focusedID == row.id, keep: CleanReviewKeep.make(candidate: row.id, in: clean, open: openKeep)) {
                focusedID = row.id
                clicks += 1
                if lock == nil { model.toggle(row, in: clean) }
            }
            .id(row.id)
        }
    }

    private func trashList(_ trash: CleanReviewPanelModel.TrashContents) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Largest in the Trash").font(.scaled(.caption, weight: .semibold)).foregroundStyle(style.muted)
                Spacer(minLength: Theme.Space.s2)
                if style == .look {
                    LookButton(title: "Open in Finder") { Finder.open(folder: trashFolder(trash)) }.fixedSize()
                } else {
                    Button("Open in Finder") { Finder.open(folder: trashFolder(trash)) }.buttonStyle(SmartCleanButtonStyle(kind: .soft)).focusEffectDisabled()
                }
            }
            .padding(.horizontal, Theme.Space.s2).frame(height: 34)
            ForEach(trash.largest) { item in
                CleanReviewTrashRow(item: item, focused: focusedID == item.id) {
                    focusedID = item.id
                    clicks += 1
                }
                .id(item.id)
            }
            if let rest = trash.rest {
                HStack {
                    Text(verbatim: rest)
                    Spacer(minLength: Theme.Space.s2)
                    if let size = trash.restSize { Text(verbatim: size).numerals() }
                }
                .font(.scaled(.caption)).foregroundStyle(style.muted)
                .padding(.leading, Theme.Space.s2 + style.iconSide + CleanReviewRowView.gap)
                .padding(.trailing, Theme.Space.s2).padding(.top, Theme.Space.s2)
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// The Trash folder the largest items sit in (core lists `~/.Trash`).
    private func trashFolder(_ trash: CleanReviewPanelModel.TrashContents) -> String {
        trash.largest.first.map { ($0.path as NSString).deletingLastPathComponent } ?? (home as NSString).appendingPathComponent(".Trash")
    }

    // MARK: Footer (RP9, RP10)

    @ViewBuilder
    private func footer(_ model: CleanReviewPanelModel, ticked: Set<String>, lock: String?) -> some View {
        if style == .look, case .card(let id)? = board {
            boardFooter(model, card: id, ticked: ticked, lock: lock)
        } else {
            tickFooter(model, ticked: ticked, lock: lock)
        }
    }

    /// A board card's panel (R6, D17): the count and figure on the left, the card's own
    /// `Select` on the right, the same control as on the card, in place of the footer tick (RP9 on the board).
    private func boardFooter(_ model: CleanReviewPanelModel, card id: SmartCleanBoard.CardID, ticked: Set<String>, lock: String?) -> some View {
        let footer = model.footer(ticked: ticked)
        let card = SmartCleanBoard.make(clean: clean, basis: clean.cachedHeadroomBasis).cards.first { $0.id == id }
        return HStack(spacing: CleanReviewRowView.gap) {
            Text(verbatim: footer.mark == .off ? "Nothing selected" : footer.text.replacingOccurrences(of: " · ", with: " selected · "))
                .font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2).monospacedDigit().lineLimit(1)
            Spacer(minLength: 0)
            LookSmartCleanBoardSelect(mark: card?.mark ?? .off, tone: .card(id), name: model.name, enabled: lock == nil && card != nil,
                                      help: lock) { clean.toggle(board: id) }
        }
    }

    private func tickFooter(_ model: CleanReviewPanelModel, ticked: Set<String>, lock: String?) -> some View {
        let footer = model.footer(ticked: ticked)
        let label = model.trash != nil ? "Include in Clean" : footer.text
        return HStack(spacing: CleanReviewRowView.gap) {
            CleanReviewTick(mark: footer.mark, locked: lock != nil)
            if style == .look {
                // The mock's `.pfc`: the footer's quiet caption.
                Text(verbatim: label).font(.scaled(.caption, weight: footer.mark == .off ? .regular : .semibold))
                    .foregroundStyle(Theme.Look.ink2).monospacedDigit().lineLimit(1)
            } else {
                Text(verbatim: label).font(.scaled(.body, weight: footer.mark == .off ? .regular : .semibold))
                    .foregroundStyle(footer.mark == .off ? Theme.textSecondary : Theme.text).monospacedDigit().lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        // The new look's frame draws the footer's hairline and height itself.
        .padding(.top, style == .look ? 0 : Theme.Space.s3)
        .overlay(alignment: .top) { if style == .today { Rectangle().fill(Theme.hairline).frame(height: 1).padding(.horizontal, -18) } }
        .contentShape(Rectangle())
        .onTapGesture { if lock == nil { model.toggleAll(in: clean, matching: model.showsTools ? query : "") } }
        .handCursor()
        .help(lock ?? "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.trash != nil ? "Include the Trash in Clean" : "Tick all of \(model.name), \(footer.text)")
        .accessibilityValue(CleanReviewTick.spoken(footer.mark))
        .accessibilityAddTraits(.isToggle)
        .accessibilityAction(.default) { if lock == nil { model.toggleAll(in: clean, matching: model.showsTools ? query : "") } }
    }

    // MARK: Keyboard (RP14)

    private func order(_ model: CleanReviewPanelModel) -> [String] {
        model.trash.map { $0.largest.map(\.id) } ?? visible(model).flatMap(\.rows).map(\.id)
    }

    private func move(_ step: Int, in model: CleanReviewPanelModel) -> KeyPress.Result {
        let ids = order(model)
        guard !ids.isEmpty else { return .ignored }
        let index = focusedID.flatMap(ids.firstIndex(of:)).map { $0 + step } ?? (step > 0 ? 0 : ids.count - 1)
        focusedID = ids[min(max(index, 0), ids.count - 1)]
        return .handled
    }

    private func path(of id: String?, in model: CleanReviewPanelModel) -> String? {
        guard let id else { return nil }
        if let trash = model.trash { return trash.largest.first { $0.id == id }?.path }
        return visible(model).flatMap(\.rows).first { $0.id == id }?.path
    }

    private func quickLook(_ model: CleanReviewPanelModel) -> KeyPress.Result {
        guard let path = path(of: focusedID, in: model) else { return .ignored }
        QuickLookPanel.shared.show(path)
        return .handled
    }

    private func tick(_ model: CleanReviewPanelModel, lock: String?) -> KeyPress.Result {
        guard let focusedID, let row = visible(model).flatMap(\.rows).first(where: { $0.id == focusedID }) else { return .ignored }
        if lock == nil { model.toggle(row, in: clean) }
        return .handled
    }
}
