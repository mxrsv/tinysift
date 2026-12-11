import SwiftUI
import TinyEngine

// The Duplicates page's parts under the toolbar (mock `heroBlock`, `list`, `groupRow`): the hero (what Move takes, or what the scan
// found, beside `Move <size> to Trash…` with its glyph in the page's tile), the strip and its legend, the kind chips with Select all,
// and the rows. Every figure is `DuplicatesState`'s, so the hero, the button, the strip and each row add up the same ticked copies.
// A row click, › or Return opens the group's copies in the modal and ticks nothing; only the tick box and Space tick.
//
// Public API
//   LookDuplicatesHero(page:folded:move:)   the hero, or folded, the one line that sticks to the page's top
//   LookDuplicatesChips(page:)              the kind chips (`· N ticked` behind a hidden chip) and Select all
//   LookDuplicatesTable(page:largest:)      the rows, drawn as the list scrolls (5,000 groups)
//   LookDuplicatesSkipped(lines:)           after a run, each group whose copies stayed and why

struct LookDuplicatesHero: View {
    let page: DuplicatesState
    let folded: Bool
    let move: () -> Void

    var body: some View {
        if folded { foldedLine } else { full }
    }

    private var done: Bool { page.phase == .done }
    private var moving: Bool { page.phase == .moving }

    /// The figure: what the scan still finds after a run, what Move takes while it runs, else the hero's own (found, then ticked).
    private var figure: LargeFilesFigure { done ? page.foundFigure : moving ? page.tickedFigure : page.heroFigure }

    private var label: String { done ? DuplicatesCopy.foundLabel : moving ? DuplicatesCopy.selectedLabel : page.heroLabel }

    private var line: String {
        DuplicatesCopy.heroLine(ticked: page.tickedGroups.count, groups: page.groups.count, extra: extraText, left: done)
    }

    /// What every extra copy frees, the `in extra copies` of the hero line: the ticked groups' own figures count in it as they stand.
    private var extraText: String {
        LargeFilesFigure(bytes: page.groups.reduce(0) { $0 &+ $1.extra }, isExact: page.groups.allSatisfy(\.isExact)).text
    }

    private var full: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            HStack(alignment: .center, spacing: Theme.Space.s4) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(label).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                        LookSmartCleanFigure(figure: CleanFigure(bytes: figure.bytes, mark: figure.mark), step: .hero)
                        Text(line).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.tail).help(line)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(label), \(figure.text), \(line)")
                Spacer(minLength: Theme.Space.s3)
                button
            }
            if !done {
                strip.frame(height: DuplicatesMetrics.strip)
                legend
            }
        }
        .padding(.leading, Theme.Space.s1)
    }

    /// The hero folded into one line that sticks to the page's top: the figure, the strip and the button (mock `.mini`).
    private var foldedLine: some View {
        HStack(spacing: Theme.Space.s4) {
            LookSmartCleanFigure(figure: CleanFigure(bytes: figure.bytes, mark: figure.mark), step: .title)
            strip.frame(height: Theme.LookSize.rowBar).frame(maxWidth: .infinity)
            button
        }
        .frame(height: DuplicatesMetrics.foldedLine)
        .padding(.horizontal, LookFrame.side)
        .lookSurface(.panel(.sticky), in: Rectangle())
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.Look.border).frame(height: 1) }
        .padding(.horizontal, -LookFrame.side)
    }

    /// `Move <size> to Trash…` with its trash glyph in the page's tile (DESIGN.md); while the move runs it counts the copies.
    private var button: some View {
        let title = moving ? DuplicatesCopy.movingButton(page.moved.done, of: page.moved.total) : done ? DuplicatesCopy.moveDisabled : page.moveLabel
        return LookHeroForwardButton(title: title, symbol: "trash", enabled: page.canMove, help: help,
                                     tile: Theme.Look.pageTile(.duplicates), folded: folded, action: move)
    }

    private var help: String? {
        if page.canMove { return nil }
        if moving { return DuplicatesCopy.movingStatus }
        if page.tickedGroups.isEmpty || done { return DuplicatesCopy.moveHelp }
        return page.scanElsewhere().map(ActionCopy.waitsForScan) ?? DuplicatesCopy.busyTitle
    }

    // MARK: The strip and its legend

    /// What the ticked copies free in the disk blue, the rest of what the scan found grey (mock `strip`).
    private var parts: (selected: UInt64, rest: UInt64) {
        let selected = page.tickedFigure.bytes
        let all = page.groups.reduce(UInt64(0)) { $0 &+ ($1.isTicked ? $1.frees : $1.extra) }
        return (selected, all > selected ? all - selected : 0)
    }

    private var strip: some View {
        let parts = parts
        let whole = Double(max(1, parts.selected &+ parts.rest))
        return LookStackedBar(segments: [
            .init(name: DuplicatesCopy.selected, value: LargeFilesFigure(bytes: parts.selected, isExact: true).text,
                  share: Double(parts.selected) / whole, color: Theme.Look.action),
            .init(name: DuplicatesCopy.notSelected, value: LargeFilesFigure(bytes: parts.rest, isExact: true).text,
                  share: Double(parts.rest) / whole, color: Theme.Look.track)
        ], gap: 2, minimum: 4)
    }

    private var legend: some View {
        let parts = parts
        return HStack(spacing: Theme.Space.s4) {
            item(DuplicatesCopy.selected, LargeFilesFigure(bytes: parts.selected, isExact: page.tickedFigure.isExact).text, Theme.Look.action)
            item(DuplicatesCopy.notSelected, LargeFilesFigure(bytes: parts.rest, isExact: page.foundFigure.isExact).text, Theme.Look.track)
            Spacer(minLength: Theme.Space.s2)
            if let free = page.freeSpace {
                item(DuplicatesCopy.freeNow, LargeFilesFigure(bytes: UInt64(max(0, free)), isExact: true).text, nil)
            }
        }
        .font(.scaled(.caption)).lineLimit(1)
    }

    private func item(_ name: String, _ value: String, _ tone: Color?) -> some View {
        HStack(spacing: Theme.Space.s1) {
            if let tone { LookSwatch(color: tone, form: .dot) }
            Text(name).foregroundStyle(Theme.Look.ink3)
            Text(value).foregroundStyle(Theme.Look.ink2).numerals()
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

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

// MARK: The rows

struct LookDuplicatesTable: View {
    let page: DuplicatesState
    /// The largest group's extra copies: every row's bar reads against it.
    let largest: UInt64

    var body: some View {
        // After a run every group shows, read-only; under review the kind chip filters.
        let rows = page.phase == .done ? page.groups : page.visibleGroups
        LazyVStack(spacing: Theme.Space.s1) {
            ForEach(rows) { group in
                LookDuplicatesRow(group: group, page: page, share: largest == 0 ? 0 : Double(group.extra) / Double(largest))
            }
        }
        .padding(Theme.Space.s2)
        .lookSurface(.card(.well), in: RoundedRectangle(cornerRadius: WindowLayout.panelRadius))
    }
}

private struct LookDuplicatesRow: View {
    let group: DuplicatesGroup
    let page: DuplicatesState
    let share: Double
    @State private var hovering = false

    var body: some View {
        let keeper = group.keeperMember?.path ?? ""
        let figure = LargeFilesFigure(bytes: group.isTicked ? group.frees : group.extra, isExact: group.isExact)
        HStack(spacing: Theme.Space.s3) {
            // The column keeps its width when the lead draws nothing (after a run), so the icons stay in line.
            ZStack { lead }.frame(width: DuplicatesMetrics.tickColumn, height: DuplicatesMetrics.tickColumn)
            ItemIcon(source: .file(keeper), size: CGSize(width: DuplicatesMetrics.icon, height: DuplicatesMetrics.icon))
            VStack(alignment: .leading, spacing: 2) {
                Text(group.name).font(.scaled(.lead)).foregroundStyle(Theme.Look.ink).lineLimit(1).truncationMode(.middle).help(group.name)
                // The folder gives way in the middle; the reason is never cut.
                HStack(spacing: 0) {
                    Text(DuplicatesCopy.keeps(DuplicatesPaths.folder(keeper))).truncationMode(.middle).help(DuplicatesPaths.display(keeper))
                    Text(" · \(group.reason)").fixedSize()
                }
                .font(.scaled(.body)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(DuplicatesCopy.files(group.members.count)).font(.scaled(.label)).foregroundStyle(Theme.Look.ink2).lineLimit(1)
                .frame(width: DuplicatesMetrics.filesColumn, alignment: .trailing)
            LookBar(share: share).frame(width: DuplicatesMetrics.barColumn)
            Text(figure.text).font(.scaled(.lead, .value)).foregroundStyle(Theme.Look.ink).numerals().lineLimit(1)
                .frame(width: DuplicatesMetrics.figureColumn, alignment: .trailing)
            Button { page.openDetails(group.id) } label: {
                Image(systemName: "chevron.right").font(.icon(.small)).foregroundStyle(Theme.Look.ink3)
                    .frame(width: DuplicatesMetrics.chevronColumn, height: DuplicatesMetrics.row)
            }
            .buttonStyle(.handPlain).help(DuplicatesCopy.showCopies).accessibilityLabel("\(DuplicatesCopy.showCopies) of \(group.name)")
        }
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: DuplicatesMetrics.row)
        .background { RoundedRectangle(cornerRadius: Theme.Radius.control).fill(hovering && page.canEdit ? Theme.Look.hover : .clear) }
        .lookSurface(.card(.toned), in: RoundedRectangle(cornerRadius: Theme.Radius.control))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .statsActivatable(cornerRadius: Theme.Radius.control, onSpace: { page.toggleGroup(group.id) }) { page.openDetails(group.id) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(group.name), \(DuplicatesCopy.files(group.members.count)), \(figure.text), \(DuplicatesCopy.keeps(DuplicatesPaths.folder(keeper)))")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: group.isTicked ? "Leave out" : "Include") { page.toggleGroup(group.id) }
    }

    /// The tick under review; after a run nothing ticks, and a group whose copies stayed wears the warning (mock `phase`).
    @ViewBuilder private var lead: some View {
        if page.phase == .done {
            if page.skippedGroups.contains(group.id) {
                Image(systemName: "exclamationmark.triangle.fill").font(.icon(.small)).foregroundStyle(Theme.Look.warning)
                    .help(page.lastRun?.skipped.first { $0.groupID == group.id }?.line ?? "")
            }
        } else {
            LookTickBox(mark: LookDuplicatesChips.mark(group.tick)).disabled(!page.canEdit || group.tickable.isEmpty)
                .tickPress(enabled: page.canEdit && !group.tickable.isEmpty) { page.toggleGroup(group.id) }
                // The row speaks as one element and names `Include` itself.
                .accessibilityHidden(true)
        }
    }
}

/// After a run: one line per group whose copies stayed, with the warning and why (mock `.lines`).
struct LookDuplicatesSkipped: View {
    let lines: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            ForEach(lines.prefix(3), id: \.self) { line in
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.icon(.small)).foregroundStyle(Theme.Look.warning)
                        .accessibilityHidden(true)
                    Text(line).font(.scaled(.body)).foregroundStyle(Theme.Look.ink2).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
            }
            if lines.count > 3 {
                Text(DuplicatesCopy.andMore(lines.count - 3)).font(.scaled(.body)).foregroundStyle(Theme.Look.ink3)
            }
        }
        .padding(.leading, Theme.Space.s1)
    }
}
