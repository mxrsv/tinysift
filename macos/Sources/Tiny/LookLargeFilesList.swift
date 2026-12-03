import SwiftUI
import TinyEngine

// Large Files' groups (LV-L1 to LV-L3, LV-L7, section 5 Large Files details; owner batch
// item 30). Mock, page `large`: `.lgg` (a group as a card),
// its band `.lgh`, the rows `.lgrow.hb` (the 28 pt pick cell, the recognition slot, the name over its reason, the figure, a size bar)
// and `.lgmore` (`Show N more · size`). A click opens the details panel, only the pick
// cell picks, group 5 has no pick and offers its app on hover; rows keep core's order and never move when picked. Nothing here moves a
// file.
//
// Public API
//   LookLargeFilesSectionCard          one group: its band (title, note, `Largest first`, picked, total, Pick all), its rows, Show N more
//   LookLargeFilesListMetrics          this list's columns (mock px, snapped where a token sits close)

struct LookLargeFilesSectionCard: View {
    let section: LargeFilesSection
    let state: LargeFilesState
    /// The groups whose `Show N more` was opened; owned by the page.
    @Binding var expanded: Set<LargeFilesGroup>
    /// The details panel is open: the band's note and order step aside.
    let compact: Bool
    /// After a click, so the page keeps the keyboard (↑↓, Space, Esc).
    let focusList: () -> Void

    var body: some View {
        let open = expanded.contains(section.group)
        // The size bar's scale: the largest file of the group, so a bar reads against its neighbours (mock `lgBar`).
        let largest = section.files.map(\.freesBytes).max() ?? 0
        VStack(alignment: .leading, spacing: 0) {
            band.padding(.bottom, Theme.Space.s1)
            ForEach(section.shown(expanded: open), id: \.id) { file in
                LookLargeFilesItemRow(file: file, state: state, largest: largest, focusList: focusList)
            }
            if !open, !section.hidden.isEmpty { showMore }
        }
        .padding(.horizontal, Theme.Space.s3).padding(.vertical, Theme.Space.s2)
        .lookCard()
    }

    // MARK: Band (mock `.lgg>.lgh`)

    private var band: some View {
        let group = section.group
        return LookGroupBand(title: group.title, note: note, picked: picked, total: group.canPick ? section.total.measure : nil, totalMark: section.total.mark, compact: compact) {
            if group.canPickAll {
                let all = section.allPicked
                LookButton(title: all ? "Clear" : "Pick all", leading: all ? "xmark" : "checkmark", height: Theme.LookSize.smallControl, bare: true) {
                    state.togglePickAll(group)
                    // A click focuses the button; Space must stay the list's Quick Look.
                    focusList()
                }
                .disabled(state.isWorking)
            } else {
                // The slot keeps its width, so every group's total sits in one column (mock `.lgslot`).
                Color.clear
            }
        }
    }

    /// The group's own line (GR1: groups 4 and 5 only): Other large files names the size filter it follows (LV-L5), group 5 why it has
    /// no pick.
    private var note: String? {
        switch section.group {
        case .otherLarge: "\(LargeFilesFigure(bytes: state.filter.minBytes, isExact: true).text) or more, not changed for 90 days"
        default: section.group.detail.isEmpty ? nil : section.group.detail
        }
    }

    /// "1.31 GB picked" in the action blue (what Move to Trash takes from this group); nil when nothing of it is picked.
    private var picked: String? {
        guard section.group.canPick, !section.pickedFiles.isEmpty else { return nil }
        return "\(section.pickedTotal.text) picked"
    }

    // MARK: Show N more (GR2, mock `.lgmore`)

    private var showMore: some View {
        let hidden = section.hidden
        let figure = LargeFilesFigure(files: hidden).text
        let pickedCount = hidden.filter { state.isPicked($0.id) }.count
        return HStack(spacing: Theme.Space.s3) {
            Color.clear.frame(width: LookLargeFilesListMetrics.pickCell)
            Color.clear.frame(width: LookRecognitionSlot.width)
            LookButton(title: "Show \(hidden.count) more · \(figure)", symbol: "chevron.down", height: Theme.LookSize.smallControl, bare: true) {
                expanded.insert(section.group)
                focusList()
            }
            .accessibilityHint("Shows the rest of \(section.group.title)")
            // A pick behind the fold is still a pick, and says so (FE-D3).
            if pickedCount > 0 {
                Text("\(pickedCount) picked").font(.scaled(.caption)).foregroundStyle(Theme.Look.actionText).numerals().lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: LookLargeFilesListMetrics.moreRow)
    }
}

/// The list's columns: the mock's grid (`28px 56px minmax(0,376px) 84px minmax(60px,1fr)`, the bar at most 260 wide), the slot snapped to
/// `LookRecognitionSlot.width`, the gap 10 to `s3` as the block specimen draws it.
enum LookLargeFilesListMetrics {
    static let pickCell: CGFloat = 28
    static let nameMax: CGFloat = 376
    static let figure: CGFloat = 84
    static let barMin: CGFloat = 60
    static let barMax: CGFloat = 260
    /// `Show N more`'s row (mock `.lgmore` 34): a table row's height.
    static let moreRow = Theme.LookSize.tableRow
}

// MARK: A row (mock `.lgrow.hb`)

private struct LookLargeFilesItemRow: View {
    let file: FfiLargeFile
    let state: LargeFilesState
    let largest: UInt64
    let focusList: () -> Void
    @State private var hovering = false

    var body: some View {
        let open = state.focusedID == file.id
        let picked = state.isPicked(file.id)
        let figure = LargeFilesFigure(files: [file])
        HStack(spacing: Theme.Space.s3) {
            pickCell(picked: picked)
            LookRecognitionSlot(icon: file.slotIcon)
            VStack(alignment: .leading, spacing: LookLargeFilesMetrics.nameGap) {
                Text(file.title).font(.scaled(.base)).foregroundStyle(state.isWorking ? Theme.Look.ink2 : Theme.Look.ink)
                    .lineLimit(1).truncationMode(.middle)
                Text(file.displayReason).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.middle)
            }
            .frame(maxWidth: LookLargeFilesListMetrics.nameMax, alignment: .leading)
            .layoutPriority(1)
            // Group 5's figure is not what it frees from here: quieter than a live one.
            // The column keeps its width: a figure with `up to` before it grows to the left, never cut or shrunk.
            MarkedFigureText(figure.measure, mark: figure.mark, quiet: Theme.Look.ink3)
                .font(.scaled(.base, file.isElsewhere ? .text : .value)).numerals().lineLimit(1).fixedSize()
                .foregroundStyle(file.isElsewhere ? Theme.Look.ink3 : Theme.Look.ink)
                .frame(width: LookLargeFilesListMetrics.figure, alignment: .trailing)
            // Neutral; blue only when picked, because blue is what Move to Trash takes (LV-C3, mock `lgBar`).
            LookBar(share: largest == 0 ? 0 : Double(file.freesBytes) / Double(largest), color: picked ? Theme.Look.action : Theme.Look.neutralMark)
                .frame(maxWidth: LookLargeFilesListMetrics.barMax)
                .frame(minWidth: LookLargeFilesListMetrics.barMin, maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: LookLargeFilesMetrics.row)
        .background { background(open: open) }
        .overlay(alignment: .trailing) { ownerButton(open: open) }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .handCursor()
        .onTapGesture {
            state.toggleDetails(file.id)
            focusList()
        }
        .keepsDetailPanelOpen()
        .help(file.path)
        // One element with the whole sentence; picking stays the default action, the owning app a named one.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(figure: figure.spoken, picked: picked))
        .accessibilityAddTraits(file.isElsewhere ? [] : .isButton)
        .accessibilityAction(.default) { if !file.isElsewhere, !state.isWorking { state.toggle(file.id) } }
        .modifier(LookLargeFilesOwnerAction(file: file))
    }

    /// The 28 pt cell; only it picks (mock: "only the pick cell ticks the row"). Group 5 keeps its room empty, so every slot lines up.
    @ViewBuilder private func pickCell(picked: Bool) -> some View {
        let side = LookLargeFilesListMetrics.pickCell
        if file.isElsewhere {
            Color.clear.frame(width: side, height: side)
        } else if state.isWorking {
            // Nothing to operate: a drawn mark, not a disabled button, so a picked one keeps full strength.
            LookTickBox(mark: picked ? .on : .off, round: true).frame(width: side, height: side)
        } else {
            Button { state.toggle(file.id) } label: {
                LookTickBox(mark: picked ? .on : .off, round: true).frame(width: side, height: side).contentShape(Rectangle())
            }
            .buttonStyle(.handPlain).focusEffectDisabled().accessibilityHidden(true)
        }
    }

    @ViewBuilder private func background(open: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control)
        if open {
            // The open row: the tables' selected fill, so a selection reads the same on every page.
            shape.fill(LinearGradient(colors: [Theme.Look.pickRowLeading, Theme.Look.pickRowTrailing], startPoint: .leading, endPoint: .trailing))
                .overlay(alignment: .leading) { LookPickBar() }
        } else if hovering {
            shape.fill(Theme.Look.hover)
        }
    }

    /// Owner item 30: group 5's app on the row as well as in the panel, on hover and while the row is open; it sits over the size bar,
    /// so nothing moves when it comes. Its click does not reach the row.
    @ViewBuilder private func ownerButton(open: Bool) -> some View {
        if file.isElsewhere, hovering || open, let title = LargeFilesElsewhereCopy.openTitle(file) {
            LookButton(title: title, leading: LookLargeFilesCopy.openSymbol, height: Theme.LookSize.smallControl) {
                LargeFilesPageActions.openOwner(file)
                focusList()
            }
            .padding(.trailing, Theme.Space.s2)
        }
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

/// Group 5's owning app as a VoiceOver action, since the row speaks as one element.
private struct LookLargeFilesOwnerAction: ViewModifier {
    let file: FfiLargeFile

    func body(content: Content) -> some View {
        if file.isElsewhere, let title = LargeFilesElsewhereCopy.openTitle(file) {
            content.accessibilityAction(named: title) { LargeFilesPageActions.openOwner(file) }
        } else {
            content
        }
    }
}
