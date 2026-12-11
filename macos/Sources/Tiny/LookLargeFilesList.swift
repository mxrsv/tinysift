import SwiftUI
import TinyEngine

// Large Files' list in Smart Clean's frame (RM9): the hero (`Found`, the figure, the stepped bar of what is picked, its legend) and one
// table card (a `Name` / `Size` header, each group a row inside it, the file rows at Smart Clean's height with their pictures at the
// row-mark size, `Show N more`, and the footer `N of M picked · size`). Groups part by space and their bold row only, no divider. A click
// on a row picks it (RM2); its `›` opens the details modal (RM3, `LookLargeFilesModal`); group 5 has no pick, a click only focuses it, and
// it offers its app on hover; rows keep core's order and never move when picked. Nothing here moves a file.
//
// Public API
//   LookLargeFilesFoundHero            the page's hero: `Found`, the figure, the picked bar and its legend
//   LookLargeFilesTable                the groups as one table card
//   LookLargeFilesListMetrics          this list's columns

/// The table's columns: Smart Clean's (`LookSmartCleanTableLayout`) so both pages line up.
enum LookLargeFilesListMetrics {
    static var pickCell: CGFloat { LookTickBox.side }
    static var bar: CGFloat { LookSmartCleanTableLayout.barWidth }
    static let figure: CGFloat = 84
    static var chevron: CGFloat { LookSmartCleanTableLayout.chevronWidth }
    static var headerHeight: CGFloat { LookSmartCleanTableLayout.headerHeight }
    static var footerHeight: CGFloat { LookSmartCleanTableLayout.footerHeight }
    /// `Show N more`'s row: a file row's height.
    static var moreRow: CGFloat { LookLargeFilesMetrics.row }
    /// Space above a group's row after the one before it (mock `.tgh`, `margin-top:8px`).
    static let groupGap = Theme.Space.s2
}

// MARK: Hero (mock `.hero`, `.seg`, `.legend`)

/// Smart Clean's hero on Large Files: what was found, and the bar and legend of what Move to Trash takes (in the disk-space blue).
struct LookLargeFilesFoundHero: View {
    let state: LargeFilesState

    static let label = "Found"
    static let notPicked = "Not picked"
    static let elsewhere = "Elsewhere"

    /// The page's forward button (Move to Trash…), at the right end of the hero row; its press is the page's `requestMove`.
    var moveHelp: String?
    var move: () -> Void = {}

    static let pickedLabel = "Picked"

    var body: some View {
        let summary = state.summary
        let steps = Self.steps(state)
        let picked = state.pickedFiles
        let pickedAny = !picked.isEmpty
        let figure = pickedAny ? CleanFigure(bytes: LargeFilesFigure(files: picked).bytes, mark: LargeFilesFigure(files: picked).mark) : summary.figure
        let words = pickedAny ? "\(picked.count) of \(summary.files) files" : Self.files(summary.files)
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            HStack(alignment: .center, spacing: Theme.Space.s3) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(pickedAny ? Self.pickedLabel : Self.label).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                        LookSmartCleanFigure(figure: figure, step: .hero)
                        Text(words).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.tail)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(pickedAny ? "Picked" : "Large files found"), \(figure.spoken), \(words)")
                Spacer(minLength: Theme.Space.s3)
                LookHeroForwardButton(title: "Move to Trash…", symbol: "trash", enabled: state.canMove, help: moveHelp,
                                      tile: Theme.Look.pageTile(.largeFiles), action: move)
            }
            LookSteppedBar(steps: steps, format: LookSmartCleanResults.bytes, height: Theme.LookSize.storageBar, spoken: "Picked to move")
            legend(steps)
        }
        .padding(.leading, Theme.Space.s2)
    }

    /// `in 3 files`.
    static func files(_ count: Int) -> String { "in \(count) \(count == 1 ? "file" : "files")" }

    /// The files the figure counts (`LargeFilesSummary`: every pickable file at the current size floor, whatever kind is shown); the
    /// bar cuts the same set, so its parts always add up to `Found`. A pick the size floor hides is not in it (the toolbar names it).
    static func counted(_ state: LargeFilesState) -> [FfiLargeFile] {
        let size = LargeFilesFilter(kind: nil, minBytes: state.filter.minBytes)
        return state.found.filter { !$0.isElsewhere && size.passesSize($0) }
    }

    /// The picks of each group in the action steps; what is counted and not picked as the track.
    static func steps(_ state: LargeFilesState) -> LookSteps {
        let counted = counted(state)
        let picked = counted.filter { state.isPicked($0.id) }
        let parts = LargeFilesGroup.allCases.filter(\.canPick).map { group in
            LookSteps.Part(name: group.title, value: Double(LargeFilesFigure(files: picked.filter { $0.group == group.rawValue }).bytes))
        }
        let rest = LargeFilesFigure(files: counted.filter { !state.isPicked($0.id) })
        return LookSteps(parts: parts, tones: .diskSpace, rest: LookSteps.Part(name: notPicked, value: Double(rest.bytes)))
    }

    /// A legend part's figure with its `up to` when any file behind it is an upper bound, as the rows and the footer write it.
    static func figure(of segment: LookSteps.Segment, state: LargeFilesState) -> String {
        let counted = counted(state)
        let files: [FfiLargeFile]
        if segment.isRest {
            files = counted.filter { !state.isPicked($0.id) }
        } else {
            let groups = Set(LargeFilesGroup.allCases.filter { segment.members.contains($0.title) }.map(\.rawValue))
            files = counted.filter { state.isPicked($0.id) && groups.contains($0.group) }
        }
        return LargeFilesFigure(bytes: UInt64(max(0, segment.value).rounded()), isExact: files.allSatisfy(\.freesIsExact)).text
    }

    /// One line where it fits; where it does not (a small window), `Elsewhere` takes a line of its own, then
    /// every part does, so no figure is ever cut or laid over another.
    private func legend(_ steps: LookSteps) -> some View {
        let away = LargeFilesFigure(files: state.found.filter(\.isElsewhere))
        // Precompute segment figures once instead of repeating inside each ViewThatFits branch.
        let rendered: [(segment: LookSteps.Segment, figure: String, help: String)] = steps.shown.map { segment in
            (segment, Self.figure(of: segment, state: state), segment.members.joined(separator: ", "))
        }
        let parts = ForEach(rendered, id: \.segment.id) { entry in
            item(entry.segment.name, entry.figure, tone: entry.segment.tone).help(entry.help)
        }
        let elsewhere = Group {
            if away.bytes > 0 { item(Self.elsewhere, away.text, tone: nil).help(LargeFilesGroup.elsewhere.detail) }
        }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Space.s4) {
                parts
                Spacer(minLength: 0)
                elsewhere
            }
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                HStack(spacing: Theme.Space.s4) { parts }
                elsewhere
            }
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                parts
                elsewhere
            }
        }
        .font(.scaled(.caption)).lineLimit(1)
    }

    private func item(_ name: String, _ value: String, tone: Color?) -> some View {
        HStack(spacing: Theme.Space.s1) {
            if let tone { LookSwatch(color: tone, form: .dot) }
            Text(name).foregroundStyle(Theme.Look.ink3)
            Text(value).foregroundStyle(Theme.Look.ink2).numerals()
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

// MARK: Table (mock `.tbl`)

struct LookLargeFilesTable: View {
    let sections: [LargeFilesSection]
    let state: LargeFilesState
    /// The groups whose `Show N more` was opened; owned by the page.
    @Binding var expanded: Set<LargeFilesGroup>
    /// After a click, so the page keeps the keyboard (↑↓, Space, Esc).
    let focusList: () -> Void

    static let nameTitle = "Name", sizeTitle = "Size"

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            header
            ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                LookLargeFilesGroupRow(section: section, state: state, focusList: focusList)
                    .padding(.top, index == 0 ? 0 : LookLargeFilesListMetrics.groupGap)
                let open = expanded.contains(section.group)
                // The size bar's scale: the largest file of the group, so a bar reads against its neighbours.
                let largest = section.files.map(\.freesBytes).max() ?? 0
                ForEach(section.shown(expanded: open), id: \.id) { file in
                    LookLargeFilesItemRow(file: file, state: state, largest: largest, focusList: focusList)
                }
                if !open, !section.hidden.isEmpty { showMore(section) }
            }
            footer
        }
        .padding(.horizontal, Theme.Space.s2)
        .lookCard()
        .accessibilityElement(children: .contain).accessibilityLabel(AppState.Screen.largeFiles.title)
    }

    private var header: some View {
        HStack(spacing: LookTableLayout.columnGap) {
            // No tick-all: groups 3 and 4 are picked one file at a time (`LargeFilesGroup.canPickAll`).
            Color.clear.frame(width: LookLargeFilesListMetrics.pickCell, height: 0)
            Text(Self.nameTitle).frame(maxWidth: .infinity, alignment: .leading)
            Text(Self.sizeTitle).frame(width: LookLargeFilesListMetrics.figure, alignment: .trailing)
            Color.clear.frame(width: LookLargeFilesListMetrics.chevron, height: 0)
        }
        .font(.scaled(.caption, .text)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: LookLargeFilesListMetrics.headerHeight)
        .accessibilityHidden(true)
    }

    private var footer: some View {
        let text = state.summary.footer(picked: state.pickLine.picked)
        return Text(text).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2).monospacedDigit().lineLimit(1).truncationMode(.tail).help(text)
            .padding(.horizontal, Theme.Space.s2)
            .frame(maxWidth: .infinity, minHeight: LookLargeFilesListMetrics.footerHeight, alignment: .leading)
    }

    // MARK: Show N more (GR2)

    private func showMore(_ section: LargeFilesSection) -> some View {
        let hidden = section.hidden
        let figure = LargeFilesFigure(files: hidden).text
        let pickedCount = hidden.filter { state.isPicked($0.id) }.count
        return HStack(spacing: LookTableLayout.columnGap) {
            Color.clear.frame(width: LookLargeFilesListMetrics.pickCell)
            Color.clear.frame(width: LookRecognitionSlot.width)
            LookButton(title: "Show \(hidden.count) more · \(figure)", symbol: "chevron.down", height: Theme.LookSize.smallControl, bare: true) {
                expanded.insert(section.group)
                focusList()
            }
            .accessibilityHint("Shows the rest of \(section.group.title)")
            // A pick behind the fold is still a pick, and says so (FE-D3).
            if pickedCount > 0 {
                Text("\(pickedCount) picked").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2).numerals().lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: LookLargeFilesListMetrics.moreRow)
    }
}

// MARK: A group's row (mock `.tgh`)

/// The group's tick (Copies and Installers: it does what `Pick all` did, a dash while part of the group is picked), its name, its note or
/// file count, what of it is picked in the action blue, and its total under the Size column.
private struct LookLargeFilesGroupRow: View {
    let section: LargeFilesSection
    let state: LargeFilesState
    let focusList: () -> Void
    @State private var hovering = false

    var body: some View {
        let group = section.group
        HStack(spacing: LookTableLayout.columnGap) {
            tick
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                Text(group.title).font(.scaled(.base, .title)).foregroundStyle(Theme.Look.ink).lineLimit(1).layoutPriority(1)
                Text(note).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.tail).help(note)
                if let picked { Text(picked).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2).numerals().lineLimit(1).fixedSize() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if group.canPick {
                MarkedFigureText(section.total.measure, mark: section.total.mark, quiet: Theme.Look.ink3)
                    .font(.scaled(.base, .value)).numerals().lineLimit(1).fixedSize().foregroundStyle(Theme.Look.ink2)
                    .frame(width: LookLargeFilesListMetrics.figure, alignment: .trailing)
            }
            Color.clear.frame(width: LookLargeFilesListMetrics.chevron, height: 0)
        }
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: LookLargeFilesMetrics.head)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// The group's own line where it has one (Other large files names the size filter it follows, group 5 why it has no pick), else
    /// its file count.
    private var note: String {
        switch section.group {
        case .otherLarge: return "\(LargeFilesFigure(bytes: state.filter.minBytes, isExact: true).text) or more, not changed for 90 days"
        default:
            if !section.group.detail.isEmpty { return section.group.detail }
            return "\(section.files.count) \(section.files.count == 1 ? "file" : "files")"
        }
    }

    /// "1.31 GB picked"; nil when nothing of it is picked.
    private var picked: String? {
        guard section.group.canPick, !section.pickedFiles.isEmpty else { return nil }
        return "\(section.pickedTotal.text) picked"
    }

    @ViewBuilder private var tick: some View {
        let side = LookLargeFilesListMetrics.pickCell
        if section.group.canPickAll {
            let count = section.pickedFiles.count
            let mark: SmartCleanCard.Mark = count == 0 ? .off : section.allPicked ? .on : .mixed
            SmartCleanRefreshTick(check: mark == .on ? .on : mark == .off ? .off : .mixed,
                                  label: section.allPicked ? "Clear \(section.group.title)" : "Pick all of \(section.group.title)",
                                  locked: state.isWorking) {
                state.togglePickAll(section.group)
                // A click focuses the tick; Space must stay the list's Quick Look.
                focusList()
            }
            .frame(width: side)
            // Drawn only under the pointer or while the group holds a pick; never removed, so focus and VoiceOver still reach it.
            .opacity(hovering || count > 0 ? 1 : 0)
        } else {
            Color.clear.frame(width: side, height: side)
        }
    }
}

// MARK: A row (mock `.trow.lft`)

private struct LookLargeFilesItemRow: View {
    let file: FfiLargeFile
    let state: LargeFilesState
    let largest: UInt64
    let focusList: () -> Void
    @State private var hovering = false

    var body: some View {
        let focused = state.focusedID == file.id
        let picked = state.isPicked(file.id)
        let figure = LargeFilesFigure(files: [file])
        // Group 5's buttons take the bar's and the size's room while they show; both are hidden, not removed, so nothing moves.
        let showsOwnerButtons = file.isElsewhere && (hovering || focused)
        HStack(spacing: LookTableLayout.columnGap) {
            pickCell(picked: picked)
            LookRecognitionSlot(icon: file.slotIcon)
            VStack(alignment: .leading, spacing: LookLargeFilesMetrics.nameGap) {
                Text(file.title).font(.scaled(.base)).foregroundStyle(state.isWorking ? Theme.Look.ink2 : Theme.Look.ink)
                    .lineLimit(1).truncationMode(.middle)
                Text(reason).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // Neutral; blue only when picked, because blue is what Move to Trash takes (LV-C3).
            LookBar(share: largest == 0 ? 0 : Double(file.freesBytes) / Double(largest), color: Theme.Look.neutralMark)
                .frame(width: LookLargeFilesListMetrics.bar)
                .opacity(showsOwnerButtons ? 0 : 1)
            // Group 5's figure is not what it frees from here: quieter than a live one. A figure with `up to` before it widens its
            // column to the left (the name gives way), never cut, shrunk or laid over the bar.
            MarkedFigureText(figure.measure, mark: figure.mark, quiet: Theme.Look.ink3)
                .font(.scaled(.base, file.isElsewhere ? .text : .value)).numerals().lineLimit(1).fixedSize()
                .foregroundStyle(file.isElsewhere ? Theme.Look.ink3 : Theme.Look.ink)
                .frame(minWidth: LookLargeFilesListMetrics.figure, alignment: .trailing)
                .opacity(showsOwnerButtons ? 0 : 1)
            LookSmartCleanRowMore(rowHovering: hovering, help: Self.detailsHelp) { state.openDetails(file.id) }
        }
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: LookLargeFilesMetrics.row)
        .background { background(picked: picked, focused: focused) }
        .overlay(alignment: .trailing) { if showsOwnerButtons { ownerButtons } }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .handCursor()
        // RM2: a click picks or unpicks, as the pick circle does; group 5 cannot be picked, so a click only puts the keys on it.
        .onTapGesture {
            if file.isElsewhere { state.focus(file.id) } else {
                state.toggle(file.id)
                state.focus(file.id)
            }
            focusList()
        }
        .help(file.path)
        // One element with the whole sentence; picking stays the default action, `Details` and the owning app named ones.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(figure: figure.spoken, picked: picked))
        .accessibilityAddTraits(file.isElsewhere ? [] : .isButton)
        .accessibilityAction(.default) { if !file.isElsewhere, !state.isWorking { state.toggle(file.id) } }
        .accessibilityAction(named: Self.detailsTitle) { state.openDetails(file.id) }
        .modifier(LookLargeFilesOwnerAction(file: file))
    }

    /// The reason, then a copy's video length, which the frame has no room for at the row-mark size (RM9).
    private var reason: String {
        guard let length = file.slotIcon.caption, file.slotIcon.layout == .timed else { return file.displayReason }
        return "\(file.displayReason) · \(length)"
    }

    static let detailsTitle = "Details"
    /// `›`'s tooltip (RM3): what it opens, and the key that previews the file.
    static let detailsHelp = "\(detailsTitle)\nSpace · Quick Look"

    /// The pick circle, which does what a click on the row does. Group 5 keeps its room empty, so every picture lines up.
    @ViewBuilder private func pickCell(picked: Bool) -> some View {
        let side = LookLargeFilesListMetrics.pickCell
        if file.isElsewhere {
            Color.clear.frame(width: side, height: side)
        } else if state.isWorking {
            // Nothing to operate: a drawn mark, not a disabled button, so a picked one keeps full strength.
            LookTickBox(mark: picked ? .on : .off, pickCircle: true).frame(width: side, height: side)
        } else {
            Button { state.toggle(file.id) } label: {
                LookTickBox(mark: picked ? .on : .off, pickCircle: true).frame(width: side, height: side)
                    .padding(SmartCleanRefreshTableLayout.tickReach).contentShape(Rectangle())
            }
            .padding(-SmartCleanRefreshTableLayout.tickReach)
            .buttonStyle(.handPlain).focusEffectDisabled().accessibilityHidden(true)
        }
    }

    /// A picked row keeps the pick bar; the row the keys are on or the pointer is over takes the hover tint, so the two stay apart.
    @ViewBuilder private func background(picked: Bool, focused: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.listRow)
        shape.fill(hovering || focused ? Theme.Look.hover : .clear)
            .overlay(alignment: .leading) { if picked { LookPickBar() } }
    }

    /// Owner item 30: group 5's Finder and app buttons on the row as well as in the modal, on hover and while the keys are on the row;
    /// they stop short of `›`. Their clicks do not reach the row.
    private var ownerButtons: some View {
        HStack(spacing: Theme.Space.s1) {
            LookIconButton(symbol: "folder", label: "Reveal \(file.title) in Finder", boxed: true, height: Theme.LookSize.smallControl) {
                Finder.reveal(file.path)
                focusList()
            }
            .help("Reveal in Finder")
            if let title = LargeFilesElsewhereCopy.openTitle(file) {
                LookButton(title: title, leading: LookLargeFilesCopy.openSymbol, height: Theme.LookSize.smallControl) {
                    LargeFilesPageActions.openOwner(file)
                    focusList()
                }
            }
        }
        .padding(.trailing, Theme.Space.s2 + LookLargeFilesListMetrics.chevron + LookTableLayout.columnGap)
    }

    private func spoken(figure: String, picked: Bool) -> String {
        let sentence = ListText.spoken(name: file.title, note: file.displayReason, value: figure, kept: false,
                                       check: file.isElsewhere ? nil : (picked ? .on : .off))
        return file.listIcon.caption.map { "\(sentence), \($0) long" } ?? sentence
    }
}

extension FfiLargeFile {
    /// LV-L7: a video shows its frame wherever it is listed (a Copies row also its length, which core measures for copies only);
    /// every other row keeps `listIcon`, the installer's app or the system's icon.
    var slotIcon: ListIcon {
        guard lensKind == .video, !isCopy, !isElsewhere else { return listIcon }
        return ListIcon(sources: [.thumbnail(path)], layout: .timed, caption: nil)
    }
}

/// Group 5's Finder and owning app as VoiceOver actions, since the row speaks as one element.
private struct LookLargeFilesOwnerAction: ViewModifier {
    let file: FfiLargeFile

    func body(content: Content) -> some View {
        if !file.isElsewhere {
            content
        } else if let title = LargeFilesElsewhereCopy.openTitle(file) {
            content
                .accessibilityAction(named: "Reveal in Finder") { Finder.reveal(file.path) }
                .accessibilityAction(named: title) { LargeFilesPageActions.openOwner(file) }
        } else {
            content.accessibilityAction(named: "Reveal in Finder") { Finder.reveal(file.path) }
        }
    }
}
