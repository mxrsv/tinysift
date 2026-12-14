import SwiftUI
import TinyEngine

/// Smart Clean's Review (RP1–RP14). It only
/// ticks: its ticks are the card's selection, so the card, the round button and Free after Clean follow them, and the round button stays
/// the only Clean (RP2). Every word and figure comes from `CleanReviewPanelModel`; nothing here reaches cleanup. Keyboard: ↑↓ move
/// between rows, Space opens Quick Look, Return ticks, Escape closes (RP14). Focus is a tint, never a ring.
/// Smart Clean's list page shows it as a modal (RM5, RM7): `cleanReviewStyle` is
/// `modal`, the frame is `LookReviewModalCard` (the category's tile, `<size> · <n> items`, ×; a scrolling body; a foot with the tick-all
/// and `Done`) and the list is flat: no tool sub-group rows, each row naming its tool first.
struct CleanReviewPanel: View {
    let clean: CleanState
    let cardID: String
    let close: () -> Void

    @State private var cache = CleanReviewPanelCache()
    @State private var focusedID: String?
    /// Bumped by a click on a row, so the panel takes keyboard focus back from whatever the click left it on.
    @State private var clicks = 0
    @Environment(\.reviewHome) private var home
    @Environment(\.cleanReviewStyle) private var style
    @Environment(\.openKeepPath) private var openKeep
    @Environment(\.keepDialogClosures) private var keepDialogClosures

    var body: some View {
        if let model = cache.model(for: clean, cardID: cardID, home: home) {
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
        .onChange(of: cardID) { _, _ in focusedID = nil }
    }

    private func frame(_ model: CleanReviewPanelModel, ticked: Set<String>, lock: String?) -> some View {
        let refocus = AnyHashable("\(cardID)/\(clicks)/\(keepDialogClosures)")
        return LookReviewModalCard(title: model.name, refocusKey: refocus, scrollTarget: focusedID, onClose: close) {
            LookCategoryMark(category: cardID)
        } trailing: {
            Text(verbatim: [model.figure, model.count].compactMap { $0 }.joined(separator: " · ")).font(.scaled(.body))
                .foregroundStyle(Theme.Look.ink3).numerals().lineLimit(1).fixedSize()
        } content: {
            VStack(alignment: .leading, spacing: Theme.Space.s2) {
                let facts = model.facts
                if !facts.isEmpty { CleanReviewLookFacts(facts: facts) }
                flatList(model, ticked: ticked, lock: lock)
            }
            .padding(.top, Theme.Space.s1)
        } footer: {
            modalFooter(model, ticked: ticked, lock: lock)
        }
    }

    // MARK: Trash

    private func trashList(_ trash: CleanReviewPanelModel.TrashContents) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Largest in the Trash").font(.scaled(.caption)).foregroundStyle(style.muted)
                Spacer(minLength: Theme.Space.s2)
                LookButton(title: "Open in Finder", height: Theme.LookSize.modalControl) { Finder.open(folder: trashFolder(trash)) }
                    .fixedSize()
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
                .padding(.leading, Theme.Space.s2)
                .padding(.trailing, Theme.Space.s2).padding(.top, Theme.Space.s2)
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// The Trash folder the largest items sit in (core lists `~/.Trash`).
    private func trashFolder(_ trash: CleanReviewPanelModel.TrashContents) -> String {
        trash.largest.first.map { ($0.path as NSString).deletingLastPathComponent } ?? (home as NSString).appendingPathComponent(".Trash")
    }

    // MARK: Modal (RM5, RM7)

    /// The modal's list: one flat run of the rows Clean can take, each naming its tool first (a category's several tools have no group row, no
    /// tick and no size of their own), then what an app holds and what is report only, each under its sentence and without checkboxes.
    private func flatList(_ model: CleanReviewPanelModel, ticked: Set<String>, lock: String?) -> some View {
        let withTool = model.showsSectionHeaders
        return LazyVStack(alignment: .leading, spacing: 0) {
            if let trash = model.trash {
                trashList(trash)
            } else {
                ForEach(ordered(model)) { section in
                    if section.kind != .tickable {
                        Text(verbatim: section.name).font(.scaled(.body)).foregroundStyle(Theme.Look.ink2).lineLimit(1)
                            .padding(.horizontal, Theme.Space.s2).padding(.top, Theme.Space.s2).accessibilityAddTraits(.isHeader)
                    }
                    modalNote(section.note)
                    ForEach(section.rows) { row in modalRow(row, model: model, ticked: ticked, lock: lock, withTool: withTool) }
                }
            }
        }
    }

    /// The sections in the order they are drawn: the modal lists the rows Clean can take first, then what an app holds and what is report only.
    /// The arrow keys, Return and Quick Look walk this same list.
    private func ordered(_ model: CleanReviewPanelModel) -> [CleanReviewPanelModel.Section] {
        CleanReviewPanelModel.flatOrder(model.sections)
    }

    private func modalRow(_ row: CleanReviewPanelModel.Row, model: CleanReviewPanelModel, ticked: Set<String>, lock: String?, withTool: Bool) -> some View {
        CleanReviewRowView(row: row, ticked: ticked.contains(row.id), lock: lock, focused: focusedID == row.id,
                           keep: CleanReviewKeep.make(candidate: row.id, in: clean, open: openKeep), showsTool: withTool,
                           tick: {
                               // The keys stay with the list, on the row just ticked.
                               focusedID = row.id
                               clicks += 1
                               model.toggle(row, in: clean)
                           }) {
            focusedID = row.id
            clicks += 1
        }
        .id(row.id)
    }

    @ViewBuilder private func modalNote(_ note: String?) -> some View {
        if let note {
            Text(verbatim: note).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, Theme.Space.s2).padding(.vertical, Theme.Space.s1)
        }
    }

    /// The foot: the tick-all with `N of M · <size>` (RP9), and a quiet `Done` that closes the modal.
    private func modalFooter(_ model: CleanReviewPanelModel, ticked: Set<String>, lock: String?) -> some View {
        let footer = model.footer(ticked: ticked)
        let label = model.trash != nil ? "Include in Clean" : footer.text
        return HStack(spacing: Theme.Space.s2) {
            HStack(spacing: style.gap) {
                CleanReviewTick(mark: footer.mark, locked: lock != nil)
                Text(verbatim: label).font(.scaled(.body)).foregroundStyle(Theme.Look.ink2).monospacedDigit().lineLimit(1)
            }
            .contentShape(Rectangle())
            .onTapGesture { if lock == nil { model.toggleAll(in: clean) } }
            .handCursor()
            .help(lock ?? "")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(model.trash != nil ? "Include the Trash in Clean" : "Tick all of \(model.name), \(footer.text)")
            .accessibilityValue(CleanReviewTick.spoken(footer.mark))
            .accessibilityAddTraits(.isToggle)
            .accessibilityAction(.default) { if lock == nil { model.toggleAll(in: clean) } }
            Spacer(minLength: 0)
            LookButton(title: "Done", height: Theme.LookSize.modalControl, font: .body, action: close)
        }
        .padding(.vertical, Theme.Space.s2)
    }

    // MARK: Keyboard (RP14)

    private func order(_ model: CleanReviewPanelModel) -> [String] {
        model.trash.map { $0.largest.map(\.id) } ?? ordered(model).flatMap(\.rows).map(\.id)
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
        return ordered(model).flatMap(\.rows).first { $0.id == id }?.path
    }

    private func quickLook(_ model: CleanReviewPanelModel) -> KeyPress.Result {
        guard let path = path(of: focusedID, in: model) else { return .ignored }
        QuickLookPanel.shared.show(path)
        return .handled
    }

    private func tick(_ model: CleanReviewPanelModel, lock: String?) -> KeyPress.Result {
        guard let focusedID, let row = ordered(model).flatMap(\.rows).first(where: { $0.id == focusedID }) else { return .ignored }
        if lock == nil { model.toggle(row, in: clean) }
        return .handled
    }
}
