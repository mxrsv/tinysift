import AppKit
import SwiftUI
import TinyEngine

// The board's Login Items sheet (spec 2026-12-13-widget-board, track B; D94, D98, D104, D106, D108, D150, D201, D242 to D248), drawn over
// the dimmed board on the shared tool-sheet blocks (`BoardToolSheet.swift`) with no render (D201). `BoardLoginItemsSheet` (logic) says
// what it shows. Each row's switch acts at once through `LoginItemsState.toggle`, the page's one flow: core switches and reads the item
// back, and the result line under the header offers Undo. No tick, no footer, no confirmation (D243). Opening the sheet reads nothing
// new: the board read the list when it showed (D94).
//
// Public API
//   BoardLoginItemsSheetView(items:...)   the header, then the result line, the card and the two groups, or the page's words with no list
//   BoardLoginItemsSheetHost(state:)      the sheet on the window's live state

struct BoardLoginItemsSheetView: View {
    struct Actions {
        var close: () -> Void = {}
        /// Back to the sheet `steps` back in the trail (D154).
        var trailBack: (Int) -> Void = { _ in }
    }

    let items: LoginItemsState
    let now: Date
    /// The sheets this one was opened from (D154): the crumb under the header names them.
    let trail: [BoardCrumbStep]
    let actions: Actions
    /// The groups whose `Show N more` was opened.
    @State private var expanded: Set<LoginItemRow.Section>
    @FocusState private var focus: String?

    /// `opened`: groups drawn past ten from the start (a scene's worst case).
    init(items: LoginItemsState, now: Date = Date(), trail: [BoardCrumbStep] = [], actions: Actions = Actions(),
         opened: Set<LoginItemRow.Section> = []) {
        self.items = items
        self.now = now
        self.trail = trail
        self.actions = actions
        _expanded = State(initialValue: opened)
    }

    var body: some View {
        let sheet = BoardLoginItemsSheet.make(items: items, now: now)
        VStack(alignment: .leading, spacing: 0) {
            BoardToolHeader(title: BoardLoginItemsSheet.title, caption: sheet.caption, offersScan: false, scanAgain: {}, stop: {},
                            close: actions.close, trail: trail, trailBack: actions.trailBack) {
                // System Settings' own icon on the way out of TinySift, then Refresh with ⌘R (D247).
                BoardSheetButton(title: LoginItemsCopy.systemSettings, icon: BoardSystemSettingsIcon.image) { items.openLoginItems() }
                    .help(LoginItemsCopy.systemSettingsHelp)
                BoardSheetButton(title: LoginItemsCopy.refresh) { items.refresh() }
                    .keyboardShortcut("r", modifiers: .command)
                    .disabled(items.isReading)
                    .help(LoginItemsCopy.refreshHelp)
            }
            switch sheet.body {
            case .list(let list):
                if let result = list.result { resultLine(result) }
                summary(list.summary)
                    .padding(.horizontal, BoardLayout.sheetInset)
                    .padding(.bottom, Theme.Space.s3)
                groups(list.groups)
            case .message(let message):
                BoardSheetCentred {
                    BoardToolMessage(title: message.title, text: message.text, spinning: message.spinning) {
                        if message.retries {
                            // ⌘R is the header's Refresh, which does the same.
                            BoardActionButton(title: BoardReason.tryAgain) { items.refresh() }
                        }
                    }
                }
            }
        }
    }

    // MARK: Result line

    private func resultLine(_ result: BoardLoginItemsSheet.Result) -> some View {
        var buttons: [BoardToolResult.Action] = []
        if result.undo {
            buttons.append(.init(title: "Undo", enabled: !items.isChanging, help: "Turn it back on") { items.undo() })
        }
        if result.opensSettings {
            buttons.append(.init(title: LoginItemsCopy.openLoginItems, help: LoginItemsCopy.systemSettingsHelp) { items.openLoginItems() })
        }
        return BoardToolResult(mark: result.mark, title: result.title, actions: buttons,
                               dismiss: result.dismissable ? { items.dismissNotice() } : nil)
    }

    // MARK: Card

    private func summary(_ summary: BoardLoginItemsSheet.Summary) -> some View {
        let whole = Double(summary.parts.reduce(0) { $0 + $1.count })
        return VStack(alignment: .leading, spacing: Theme.Space.s3) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                Text(summary.figure).font(Theme.number(.figure)).foregroundStyle(Theme.Look.Board.value).lineLimit(1)
                Text(summary.counts).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.caption).numerals().lineLimit(1)
            }
            LookStackedBar(segments: summary.parts.map { part in
                LookStackedBar.Segment(name: part.name, value: "\(part.count)", share: whole > 0 ? Double(part.count) / whole : 0,
                                       color: Self.color(part.fill))
            }, gap: BoardLayout.sheetBarGap)
            .frame(height: BoardLayout.sheetBar)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Look.Board.barRadius))
            .accessibilityHidden(true)
            LookLegend(items: summary.parts.map { LookLegend.Item(name: $0.name, value: "\($0.count)", color: Self.color($0.fill)) },
                       packed: true, summary: true)
        }
        // The rows' inset at the sides, so the figure, the bar and the legend start and end where the rows do.
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .padding(.vertical, Theme.Space.s4)
        .background(Theme.Look.Board.row, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary.spoken)
    }

    /// Running white, waiting the disk sheet's middle shade, off the bar's free fill: three parts that each reach 3:1 on the sheet and
    /// are also told apart by their gaps and the legend's words (DESIGN.md "Board › Colour roles").
    static func color(_ fill: BoardLoginItemsSheet.Part.Fill) -> Color {
        switch fill {
        case .value: Theme.Look.Board.value
        case .waiting: Theme.Look.Board.diskShades[BoardLoginItemsSheet.waitingShade]
        case .off: Theme.Look.Board.free
        }
    }

    // MARK: Groups

    private func groups(_ groups: [BoardLoginItemsSheet.Group]) -> some View {
        let shown = groups.flatMap { self.shown($0) }
        return BoardToolList(ids: shown.map(\.id), rows: shown.count + groups.count, focus: $focus, path: { _ in nil }, content: {
            ForEach(groups) { group in groupView(group) }
        })
    }

    private func shown(_ group: BoardLoginItemsSheet.Group) -> [BoardLoginItemsSheet.Row] {
        expanded.contains(group.section) ? group.rows : Array(group.rows.prefix(BoardLoginItemsSheet.rowLimit))
    }

    private func groupView(_ group: BoardLoginItemsSheet.Group) -> some View {
        let rows = shown(group)
        let hidden = group.rows.count - rows.count
        return VStack(alignment: .leading, spacing: BoardLayout.sheetRowGap) {
            BoardToolGroupHeader(name: group.title, note: group.note, figure: group.figure)
            ForEach(rows) { row in
                BoardLoginItemRow(row: row, busy: items.changing[row.id] != nil, focus: $focus) { items.toggle(row.id) }
            }
            if hidden > 0 {
                BoardToolMoreLine(title: BoardLoginItemsSheet.more(hidden)) { expanded.insert(group.section) }
                    .accessibilityHint("Shows the rest of \(group.title)")
            }
        }
    }
}

/// One item (D244, D245): the tick's room (a lock where only System Settings can switch it), the owner's logo, the name over its second
/// line, and the switch. The row opens nothing. A locked switch is dimmed in place, says why on hover and answers a press with the
/// result line (`LoginItemsState.toggle`).
private struct BoardLoginItemRow: View {
    let row: BoardLoginItemsSheet.Row
    let busy: Bool
    var focus: FocusState<String?>.Binding
    let toggle: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            if let help = row.lockedHelp {
                Image(systemName: "lock").font(.icon(.small)).foregroundStyle(Theme.Look.Board.value)
                    .frame(width: LookTickBox.side, height: LookTickBox.side).help(help).accessibilityHidden(true)
            } else {
                Color.clear.frame(width: LookTickBox.side, height: 1)
            }
            ItemIcon(source: logo, size: CGSize(width: BoardLayout.sheetPicture, height: BoardLayout.sheetPicture))
                .frame(width: BoardLayout.sheetPicture, height: BoardLayout.sheetPicture)
            VStack(alignment: .leading, spacing: BoardLayout.sheetRowLine) {
                Text(verbatim: row.name).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.value)
                    .lineLimit(1).truncationMode(.tail).mayCutOff().help(row.name)
                second
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            // The row holds the list's focus (↑ and ↓), whatever its switch shows: a click or Return puts the focus on it, and Space
            // presses its switch, as a click on the switch does.
            .statsActivatable(cornerRadius: Theme.Look.Board.rowRadius, focusTint: Theme.Look.Board.rowHover, focus: focus, id: row.id,
                              onSpace: busy ? nil : toggle) { focus.wrappedValue = row.id }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(row.spoken)
            switchControl
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .frame(minHeight: BoardLayout.sheetRow)
        .background(hovering ? Theme.Look.Board.rowHover : Theme.Look.Board.row, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
        .onHover { hovering = $0 }
        .accessibilityElement(children: .contain)
    }

    /// The owner's warning in orange, a quiet note, then the owner, when it starts, `Running` and what it runs, cut from the middle.
    private var second: some View {
        HStack(spacing: Theme.Space.s1) {
            if let warning = row.warning {
                Image(systemName: Severity.warning.symbol).font(.icon(.micro)).accessibilityHidden(true)
                    .foregroundStyle(Theme.Look.Board.warning)
                Text(verbatim: warning).foregroundStyle(Theme.Look.Board.warning).fixedSize()
                Text(verbatim: "·")
            }
            if let note = row.note {
                Text(verbatim: note).fixedSize()
                Text(verbatim: "·")
            }
            Text(verbatim: row.line).truncationMode(.middle).mayCutOff().help(row.line)
        }
        .font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
    }

    /// An item's logo: its owner's app icon; a dashed app where the app is gone; a question mark where no app owns it.
    private var logo: ItemIconSource {
        if !row.named || row.ownerState == .unknown { return .symbol("questionmark.app") }
        if row.ownerState == .gone { return .symbol("app.dashed") }
        guard let path = row.iconPath else { return .symbol(ItemIcon.missingAppSymbol) }
        return .app(bundlePath: path)
    }

    /// The real state read back. While its change runs, a spinner in the switch's own frame.
    @ViewBuilder private var switchControl: some View {
        let track = Theme.LookSize.switchTrack
        if busy {
            Capsule().fill(Theme.Look.Board.button).frame(width: track.width, height: track.height)
                .overlay { ProgressView().controlSize(.mini) }
                .accessibilityElement(children: .ignore).accessibilityLabel(row.name).accessibilityValue("Changing")
        } else if let help = row.lockedHelp {
            Toggle(row.name, isOn: .constant(row.on)).labelsHidden().toggleStyle(SettingsSwitchStyle()).fixedSize()
                .disabled(true).allowsHitTesting(false).accessibilityHidden(true)
                .contentShape(Rectangle())
                .statsActivatable(cornerRadius: track.height / 2, action: toggle)
                .help(help)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(row.name)
                .accessibilityValue(row.on ? "On, locked" : "Off, locked")
                .accessibilityHint(help)
                .accessibilityAddTraits(.isButton)
        } else {
            Toggle(row.name, isOn: Binding(get: { row.on }, set: { _ in toggle() })).labelsHidden().toggleStyle(SettingsSwitchStyle())
                .fixedSize()
        }
    }
}

/// System Settings' own icon, read once from the installed app by its bundle id; nil (the button shows its title alone) where macOS has
/// no such app.
@MainActor enum BoardSystemSettingsIcon {
    static let bundleID = "com.apple.systempreferences"
    static let image: NSImage? = BoardAppIcon.image(bundleID)
}

/// The sheet on the window's state. Opening it reads nothing new (D94): the board read the list when it showed, and reads it once here
/// too if it never has. It does check the items the launch left unchecked, in folders macOS asks about (D268).
struct BoardLoginItemsSheetHost: View {
    let state: AppState

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            BoardSheetFrame(close: close) {
                BoardLoginItemsSheetView(items: state.loginItems, now: context.date, trail: state.boardCrumb(now: context.date),
                                         actions: BoardLoginItemsSheetView.Actions(close: close, trailBack: { state.boardBack(steps: $0) }))
            }
        }
        .onAppear { state.loginItems.sheetOpened() }
    }

    private func close() { state.boardSheet = nil }
}
