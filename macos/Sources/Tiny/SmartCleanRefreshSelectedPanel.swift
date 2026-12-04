import SwiftUI

/// `Selected to clean` (SC-F40, SC-F41; the mock's `allPanel`): `Review Selected…` opens the
/// Review modal (RM5, RM7) on every group selected when it opened (`SmartCleanSelectedToClean`,
/// frozen). The header reads the band's figure; the box says what the band's Clean would confirm for the whole selection; each group has
/// one head with its three-state tick and amount and its items under it, flat (no tool sub-group rows; a row names its tool first); the foot
/// reads `N of M folders · <figure>` and `Done`. It only ticks (RP2): a tick here is the table's, so the band and its Clean follow at once.
/// Ticks lock while a scan or a clean runs (RP12). Keys as the built panel (RP14): ↑↓ move between rows, Space opens Quick Look, Return
/// ticks, Escape closes.
struct SmartCleanRefreshSelectedPanel: View {
    let list: SmartCleanSelectedToClean
    /// The table as it stands now: the band's figure and selection, and each listed group's row.
    let results: SmartCleanRefreshResults
    let clean: CleanState
    let close: () -> Void

    @State private var models = SmartCleanSelectedModels()
    @State private var focusedID: String?
    /// Bumped by a click on a row, so the panel takes keyboard focus back from whatever the click left it on.
    @State private var clicks = 0
    @Environment(\.reviewHome) private var home
    @Environment(\.openKeepPath) private var openKeep
    @Environment(\.keepDialogClosures) private var keepDialogClosures

    var body: some View {
        let lock = CleanReviewPanelModel.lockReason(clean)
        let ticked = clean.selection
        let sections = list.sections(in: results, clean: clean) { models.model(for: clean, cardID: $0, home: home) }
        let facts = SmartCleanSelectedToClean.facts(removal: results.layout.selection, clean: clean)
        LookReviewModalCard(title: SmartCleanSelectedToClean.title,
                            refocusKey: AnyHashable("\(clicks)/\(keepDialogClosures)"), scrollTarget: focusedID, onClose: close) {
            EmptyView()
        } trailing: {
            Text(verbatim: results.band.figureText).font(.scaled(.body)).foregroundStyle(Theme.Look.ink3).numerals().lineLimit(1).fixedSize()
        } content: {
            VStack(alignment: .leading, spacing: Theme.Space.s2) {
                if !facts.isEmpty { CleanReviewLookFacts(facts: facts) }
                groups(sections, ticked: ticked, lock: lock)
            }
            .padding(.top, Theme.Space.s1)
        } footer: {
            HStack(spacing: Theme.Space.s2) {
                Text(verbatim: list.footer(in: results, clean: clean)).font(.scaled(.body)).foregroundStyle(Theme.Look.ink2).monospacedDigit()
                    .lineLimit(1)
                Spacer(minLength: 0)
                LookButton(title: "Done", height: Theme.LookSize.modalControl, font: .body, action: close)
            }
            .padding(.vertical, Theme.Space.s2)
        }
        .environment(\.cleanReviewStyle, .modal)
        .onKeyPress(.downArrow) { move(1, in: sections) }
        .onKeyPress(.upArrow) { move(-1, in: sections) }
        .onKeyPress(.space) { quickLook(sections) }
        .onKeyPress(.return) { tick(sections, lock: lock) }
        .onChange(of: focusedID) { _, id in QuickLookPanel.shared.follow(path(of: id, in: sections)) }
    }

    private func groups(_ sections: [SmartCleanSelectedToClean.Section], ticked: Set<String>, lock: String?) -> some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(Array(sections.enumerated()), id: \.element.row.id) { index, section in
                SmartCleanSelectedGroupHead(row: section.row, first: index == 0, lock: lock) {
                    SmartCleanRefreshResults.perform(section.row.tickBox, in: clean) { _ in }
                }
                items(of: section.review, ticked: ticked, lock: lock)
            }
        }
    }

    /// A group's items as the built panel lists them, under its own head: the rows of each of its categories in the panel's order, a held
    /// or report-only category under its sentence and without checkboxes (RP8); the Trash's largest items and the rest (RP10).
    @ViewBuilder
    private func items(of review: CleanReviewPanelModel, ticked: Set<String>, lock: String?) -> some View {
        if let trash = review.trash {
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
                .font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
                .padding(.leading, Theme.Space.s2)
                .padding(.trailing, Theme.Space.s2).padding(.vertical, Theme.Space.s1)
                .accessibilityElement(children: .combine)
            }
        } else {
            ForEach(review.sections) { part in
                if let note = part.note {
                    Text(verbatim: note).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2).fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, CleanReviewPanelStyle.modal.nameInset).padding(.trailing, Theme.Space.s2).padding(.vertical, Theme.Space.s1)
                }
                ForEach(part.rows) { row in
                    CleanReviewRowView(row: row, ticked: ticked.contains(row.id), lock: lock, focused: focusedID == row.id,
                                       keep: CleanReviewKeep.make(candidate: row.id, in: clean, open: openKeep),
                                       showsTool: review.showsSectionHeaders) {
                        focusedID = row.id
                        clicks += 1
                        if lock == nil { review.toggle(row, in: clean) }
                    }
                    .id(row.id)
                }
            }
        }
    }

    // MARK: Keyboard (RP14)

    private func order(_ sections: [SmartCleanSelectedToClean.Section]) -> [String] {
        sections.flatMap { section in section.review.trash.map { $0.largest.map(\.id) } ?? section.review.sections.flatMap(\.rows).map(\.id) }
    }

    private func move(_ step: Int, in sections: [SmartCleanSelectedToClean.Section]) -> KeyPress.Result {
        let ids = order(sections)
        guard !ids.isEmpty else { return .ignored }
        let index = focusedID.flatMap(ids.firstIndex(of:)).map { $0 + step } ?? (step > 0 ? 0 : ids.count - 1)
        focusedID = ids[min(max(index, 0), ids.count - 1)]
        return .handled
    }

    private func path(of id: String?, in sections: [SmartCleanSelectedToClean.Section]) -> String? {
        guard let id else { return nil }
        for section in sections {
            if let trash = section.review.trash, let item = trash.largest.first(where: { $0.id == id }) { return item.path }
            if let row = section.review.sections.flatMap(\.rows).first(where: { $0.id == id }) { return row.path }
        }
        return nil
    }

    private func quickLook(_ sections: [SmartCleanSelectedToClean.Section]) -> KeyPress.Result {
        guard let path = path(of: focusedID, in: sections) else { return .ignored }
        QuickLookPanel.shared.show(path)
        return .handled
    }

    private func tick(_ sections: [SmartCleanSelectedToClean.Section], lock: String?) -> KeyPress.Result {
        guard let focusedID else { return .ignored }
        for section in sections {
            guard let row = section.review.sections.flatMap(\.rows).first(where: { $0.id == focusedID }) else { continue }
            if lock == nil { section.review.toggle(row, in: clean) }
            return .handled
        }
        return .ignored
    }
}

/// A group's head in `Selected to clean` (the mock's `.psec.g`): its three-state tick, its name, its amount (`248 MB of 1.86 GB` when part
/// is ticked, `up to` for a prune), a hairline above every group but the first. A click on it is the table's tick box (SL6), so the band moves
/// with it; locked while a scan or a clean runs.
private struct SmartCleanSelectedGroupHead: View {
    let row: SmartCleanResultRow
    let first: Bool
    let lock: String?
    let toggle: () -> Void
    @State private var hovering = false

    private var amount: String { row.of.map { "\(row.figure) \($0)" } ?? row.figure }
    private var amountSpoken: String { row.of.map { "\(row.figureSpoken) \($0)" } ?? row.figureSpoken }

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            LookTickBox(mark: row.check.lookMark, compact: true).opacity(lock == nil ? 1 : CleanReviewLookLayout.lockedOpacity)
            // The modal draws every text regular except its title (RM7).
            Text(verbatim: row.name).font(.scaled(.body)).foregroundStyle(Theme.Look.ink).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: Theme.Space.s2)
            Text(verbatim: amount).font(.scaled(.body)).foregroundStyle(Theme.Look.ink2).numerals().lineLimit(1).fixedSize()
        }
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: Theme.LookSize.modalSection)
        .background(hovering && lock == nil ? Theme.Look.hover : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
        .padding(.top, first ? 0 : Theme.Space.s2)
        .overlay(alignment: .top) { if !first { Rectangle().fill(Theme.Look.hairline).frame(height: 1) } }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { if lock == nil { toggle() } }
        .modifier(SmartCleanSelectedHand(on: lock == nil))
        .help(lock ?? "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.name), \(amountSpoken)")
        .accessibilityValue(CleanReviewTick.spoken(row.check))
        .accessibilityAddTraits([.isHeader, .isToggle])
        .accessibilityAction(.default) { if lock == nil { toggle() } }
    }
}

/// The hand only over a head a click changes.
private struct SmartCleanSelectedHand: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View {
        if on { content.handCursor() } else { content }
    }
}

/// The built panel's model per listed group, each kept until its discovery changes (`CleanReviewPanelCache`); the panel owns one.
@MainActor final class SmartCleanSelectedModels {
    private var caches: [String: CleanReviewPanelCache] = [:]

    func model(for clean: CleanState, cardID: String, home: String) -> CleanReviewPanelModel? {
        let cache = caches[cardID] ?? CleanReviewPanelCache()
        caches[cardID] = cache
        return cache.model(for: clean, cardID: cardID, home: home)
    }
}
