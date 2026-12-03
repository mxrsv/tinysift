import SwiftUI
import TinyEngine

/// Every category as one row, grouped by what happens after a move and largest first.
struct CleanCategoryList: View {
    let clean: CleanState
    @Environment(\.previewedPopover) private var previewed

    var body: some View {
        let layout = CleanState.layout(clean.categories)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(layout.sections) { section in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        sectionCheckbox(section)
                        Text(CleanCopy.groupTitle(section.group)).font(.scaled(.body, weight: .semibold))
                        Text(CleanCopy.groupNote(section.group, mode: clean.deleteMode, idleDays: clean.idleDays(for: section.categories.first?.id ?? ""))).font(.scaled(.caption)).foregroundStyle(Theme.textMuted)
                    }
                    .padding(.horizontal, Theme.Space.s1).padding(.top, Theme.Space.s4).padding(.bottom, Theme.Space.s2)
                    .accessibilityAddTraits(.isHeader)
                    VStack(spacing: 0) {
                        let rows = section.categories.sorted { $0.totalBytes > $1.totalBytes }
                        ForEach(rows, id: \.id) { category in
                            CleanCategoryRow(category: category, clean: clean)
                            if category.id != rows.last?.id { Rectangle().fill(Theme.hairline).frame(height: 1).padding(.horizontal, Theme.Space.s3) }
                        }
                    }.padding(Theme.Space.s1).groupSurface()
                    // Snapshot scenes draw a row's popover inline; its section stays above the sections after it.
                    .zIndex(section.categories.contains { "clean-\($0.id)" == previewed } ? 1 : 0)
                }
                if !layout.checkedEmpty.isEmpty {
                    Label(CleanCopy.checkedEmpty(layout.checkedEmpty.map(\.label)), systemImage: "checkmark.circle")
                        .font(.scaled(.caption)).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, Theme.Space.s1).padding(.top, Theme.Space.s4)
                }
            }.padding(.bottom, Theme.Space.s4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Ticks or clears the whole section in one click; nothing when the section has no row it can tick (Report only).
    @ViewBuilder private func sectionCheckbox(_ section: CleanState.GroupSection) -> some View {
        if !clean.sectionRows(section.categories).isEmpty {
            let check = clean.checkState(ofSection: section.categories)
            // Two sources render off/mixed/on; only the first acts, once per click.
            Toggle("Select all in \(CleanCopy.groupTitle(section.group))", sources: [
                Binding(get: { check != .off }, set: { _ in clean.toggle(section: section.categories) }),
                Binding(get: { check == .on }, set: { _ in })
            ], isOn: \.self)
            .tickBoxToggleStyle().labelsHidden().handCursor()
            // Over the rows' checkboxes: a section's tick and its rows' ticks share one column.
            .padding(.leading, Theme.Space.s1 + Theme.Space.s3 - Theme.Space.s1)
        }
    }
}

/// One category as a two-line row (D7): checkbox, name, no badges, the selected count only when part of the
/// category is ticked, size and ›; under the name one muted line says whose it is and what removing it does (CL1). A click on
/// the row ticks or clears it like its checkbox; › opens its read-only popover (why it is here, how it comes back, its
/// largest items), and so does a click on a row that cannot be ticked. Exceptions that change what to do stay on the row,
/// because a popover can be missed. After a run the row shows what happened to it (CL12–CL13).
struct CleanCategoryRow: View {
    let category: FfiCleanCategory
    let clean: CleanState
    @State private var hovering = false
    @State private var open = false
    @Environment(\.previewedPopover) private var previewed

    var body: some View {
        let outcome = clean.rowOutcome(for: category.id)
        let cleaned = outcome.flatMap { CleanRowLine.cleaned(category, $0) }
        let selectable = cleaned == nil && CleanState.isSelectable(category)
        let check = selectable ? clean.checkState(of: category) : .off
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            // The whole row ticks it, as macOS lists do, the gaps and edges included; the checkbox sits over the button's
            // empty first column. Details live behind › alone, so a tick never opens them.
            Button { activate(selectable) } label: {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s3) {
                    Color.clear.frame(width: 16, height: 1)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(category.label).font(.scaled(.body, weight: .medium)).lineLimit(1)
                            .foregroundStyle(cleaned == nil ? Theme.text : Theme.textMuted)
                            .accessibilityLabel("\(category.label), \(cleaned?.spoken ?? spokenRisk)")
                        secondaryLine(cleaned: cleaned, outcome: outcome)
                        if cleaned == nil { exceptions }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if check == .mixed {
                        let selected = category.candidates.filter { clean.selection.contains($0.id) }.count
                        Text("\(selected) of \(category.candidates.count)").font(.scaled(.caption)).foregroundStyle(Theme.textSecondary)
                            .monospacedDigit().accessibilityLabel("\(selected) of \(CleanCopy.items(category.candidates.count)) selected")
                    }
                    sizeColumn(cleaned: cleaned, outcome: outcome)
                }
                // The row's height belongs to the button, so a click just above or below the name still ticks it.
                .padding(.vertical, Self.rowPadding).padding(.leading, Theme.Space.s3).padding(.trailing, Theme.Space.s3)
                .contentShape(Rectangle())
            }
            .buttonStyle(.handPlain)
            .accessibilityHint(selectable ? "Selects or clears this category" : "Shows why it is listed, how it comes back and its largest items")
            // The row says the tick's state too, so its stop is not a bare name beside the checkbox's.
            .accessibilityValue(selectable ? (check == .on ? "selected" : check == .mixed ? "partly selected" : "not selected") : "")
            .overlay(alignment: Alignment(horizontal: .leading, vertical: .firstTextBaseline)) {
                Group {
                    if let cleaned {
                        Image(systemName: cleaned.symbol).font(.icon(.small)).foregroundStyle(Theme.textMuted).accessibilityHidden(true)
                    } else {
                        checkbox(selectable, check: check)
                    }
                }
                .frame(width: 16).padding(.leading, Theme.Space.s3)
            }
            Button { open.toggle() } label: {
                Image(systemName: "chevron.right").font(.icon(.small, weight: .semibold))
                    .foregroundStyle(hovering || open ? Theme.text : Theme.textMuted).frame(width: 16, height: 20).contentShape(Rectangle())
            }
            .buttonStyle(.handPlain)
            .accessibilityLabel("\(category.label) details")
            .help("Why it is listed, how it comes back and its largest items")
            // On the button, which can take focus, so dismissing the popover returns focus to it.
            .detailPopover(isPresented: $open, id: popoverID, label: "\(category.label) details", edge: .bottom,
                           previewOffset: CGSize(width: -400, height: 34)) {
                CleanCategoryPopover(category: category, clean: clean, close: { open = false })
            }
        }
        .padding(.trailing, Theme.Space.s3)
        .background(rowFill(selected: check != .off), in: RoundedRectangle(cornerRadius: Theme.Radius.control))
        .onHover { hovering = $0 }
        .accessibilityElement(children: .contain)
        // Snapshot scenes draw the popover inline; the row stays above the rows after it.
        .zIndex(previewed == popoverID ? 1 : 0)
    }

    /// The owner and consequence; after a run, what was freed or moved, and for a partly cleaned row what was left.
    @ViewBuilder private func secondaryLine(cleaned: CleanRowLine.Cleaned?, outcome: CleanRowOutcome?) -> some View {
        if let cleaned {
            muted(cleaned.line)
        } else if let outcome {
            let partial = CleanRowLine.partial(outcome)
            let lead = [partial.cleaned, partial.warning == nil ? nil : ""].compactMap { $0 }.joined(separator: " · ")
            // One Text so a narrow row truncates the line, not the symbol.
            (Text(lead).foregroundColor(Theme.textMuted)
                + Text(partial.warning.map { "\(Image(systemName: "exclamationmark.triangle")) \($0)" } ?? "")
                .foregroundColor(Theme.warning.text))
                .font(.scaled(.caption)).lineLimit(1).accessibilityLabel(partial.spoken)
        } else if let line = CleanRowLine.secondary(for: category, selection: clean.selection, pruned: CleanState.prunes(category, mode: clean.deleteMode),
                                                 idleDays: clean.idleDays(for: category.id)) {
            muted(line)
        }
    }

    private func muted(_ text: String) -> some View {
        Text(text).font(.scaled(.caption)).foregroundStyle(Theme.textMuted).lineLimit(1)
    }

    /// The size with its mark (a ceiling's words before it, a floor's `+` hung after it), or the neutral badge of a cleaned row. A partly cleaned row shows only what is left.
    @ViewBuilder private func sizeColumn(cleaned: CleanRowLine.Cleaned?, outcome: CleanRowOutcome?) -> some View {
        if let cleaned {
            // Not dimmed with the rest of the row: this is the answer to what happened.
            Text(cleaned.badge).font(.scaled(.caption, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                .padding(.horizontal, 10).padding(.vertical, 3).background(Theme.Track.quiet, in: Capsule())
                .accessibilityHidden(true)
        } else if category.status == .found {
            let size = CleanRowLine.size(category, bytes: outcome?.remainingBytes)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                if !size.mark.lead.isEmpty { Text(size.mark.lead).font(.scaled(.caption)).foregroundStyle(Theme.textMuted).accessibilityHidden(true) }
                Text(size.value).foregroundStyle(Theme.text).hangingTrail(size.mark, color: Theme.textMuted)
            }
            .font(Theme.number(.lead)).lineLimit(1).minimumScaleFactor(0.8).accessibilityElement(children: .ignore).accessibilityLabel(size.spoken)
        } else {
            Text("—").font(Theme.number(.lead)).foregroundStyle(Theme.textMuted)
        }
    }

    private static let rowPadding: CGFloat = 8

    private func activate(_ selectable: Bool) {
        if selectable { clean.click(category: category) } else { open.toggle() }
    }

    private var popoverID: String { "clean-\(category.id)" }

    @ViewBuilder private func checkbox(_ selectable: Bool, check: CleanState.CheckState) -> some View {
        if selectable {
            // Two sources render off/mixed/on; only the first acts, once per click.
            Toggle("Select \(category.label)", sources: [
                Binding(get: { check != .off }, set: { _ in clean.click(category: category) }),
                Binding(get: { check == .on }, set: { _ in })
            ], isOn: \.self)
            .tickBoxToggleStyle().labelsHidden().handCursor()
        } else {
            Color.clear.frame(height: 16)
        }
    }

    /// Risk, report-only and administrator deletion are spoken, not drawn as badges (CL4, CL5): a Review row outside Rebuilt
    /// automatically is only ticked by you, and its secondary line states the cost.
    private var spokenRisk: String {
        let risk = CleanCopy.riskWord(CleanState.asksForReview(category) ? category.risk : .safe).capitalized
        let admin = category.needsAdmin ? ", \(CleanCopy.adminSpoken)" : ""
        return (CleanState.isActionable(category) ? risk : "\(risk), report only") + admin
    }

    /// What was skipped or held back, or cannot come back: each changes what to do, so it stays on the row.
    @ViewBuilder private var exceptions: some View {
        if let status = CleanCopy.rowStatus(of: category) {
            note(status, symbol: "exclamationmark.triangle", color: Theme.warning.text)
        }
        let sensitive = category.candidates.filter(CleanState.isSensitive).count
        if sensitive > 0 { note(CleanCopy.privateRowNote(sensitive), symbol: "exclamationmark.shield", color: Theme.warning.text) }
        if let refused = CleanCopy.refusedRow(category) { note(refused, symbol: "eye.slash", color: Theme.textSecondary) }
        if category.comesBack == .notRecoverable {
            StatusPill(CleanCopy.comesBack(.notRecoverable), symbol: "exclamationmark.triangle", tone: Theme.warning)
        } else if clean.deleteMode == .trash, CleanState.isPermanentByNature(category) {
            // Its section reads "Moved to the Trash", which this row cannot do.
            StatusPill(CleanCopy.noTrashRoute, symbol: "exclamationmark.triangle", tone: Theme.warning)
        }
    }

    private func note(_ text: String, symbol: String, color: Color) -> some View {
        Label(text, systemImage: symbol).font(.scaled(.caption)).foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func rowFill(selected: Bool) -> Color {
        selected ? Theme.Selection.pickRow : hovering || open ? Theme.Soft.hover : .clear
    }
}
