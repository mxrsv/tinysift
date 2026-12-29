import SwiftUI

// The menu bar popover as a small board (spec 2026-12-14-menubar-board, layout B, M10): the header with the wordmark, the search field
// and Settings; one strip with no label holding three rows of the board's tiles; a plain Top apps list; the footer with the state words
// and `Open TinySift`. While text is typed the search's results take the strip's and the list's place, and the popover keeps its
// height (`MenuBarPopover`).
//
// Public API
//   MenuBarBoardFrame(board:search:searchFocus:pending:visit:actions:height:results:)

struct MenuBarBoardFrame<Results: View>: View {
    let board: MenuBarBoard
    /// The search field's text (QS-U02).
    @Binding var search: String
    /// Counts the clicks in the results that took the keyboard focus off the field: each gives it back.
    var searchFocus = 0
    /// The search waits for the popover's own sample.
    var pending = false
    /// Counts the popover's opens: each open gives the field the keyboard focus.
    var visit = 0
    let actions: PopoverActions
    var height = MenuBarBoardSize.height(visible: nil, rows: nil)
    /// The Top apps row a scene draws as pointed at.
    var pointedApp: String?
    @ViewBuilder let results: () -> Results

    var body: some View {
        let searching = !PopoverSearch.text(search).isEmpty
        let rows = max(0, min(MenuBarBoard.appCount,
                              Int(((height - MenuBarBoardSize.fixed) / (MenuBarBoardSize.row + MenuBarBoardSize.rowGap)).rounded(.down))))
        VStack(spacing: MenuBarBoardSize.gap) {
            header.padding(.horizontal, MenuBarBoardSize.edge)
            Group {
                if searching {
                    results().padding(.horizontal, MenuBarBoardSize.edge)
                } else {
                    VStack(spacing: MenuBarBoardSize.gap) {
                        strip
                        MenuBarBoardApps(apps: board.apps, rows: rows, open: actions.openApp, quit: PopoverRefreshSwitch.isOn ? actions.quitRow : nil,
                                 quitHeld: actions.quitHeld, visit: visit, pointed: pointedApp)
                            .padding(.horizontal, MenuBarBoardSize.edge)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            MenuBarBoardFooter(pill: board.pill, open: actions.openWindow).padding(.horizontal, MenuBarBoardSize.edge)
        }
        .padding(MenuBarBoardSize.inset)
        .frame(width: MenuBarBoardSize.width, height: height, alignment: .top)
        .background(Theme.Look.Board.popover)
        .lookAppearance()
        .accessibilityElement(children: .contain)
    }

    private var header: some View {
        HStack(spacing: Theme.Space.s2) {
            Text(verbatim: "TinySift").font(.scaled(.label, .title)).foregroundStyle(Theme.Look.Board.value).accessibilityAddTraits(.isHeader)
            Spacer(minLength: Theme.Space.s2)
            PopoverSearchBar(text: $search, focusToken: visit &+ searchFocus, pending: pending)
                .frame(width: MenuBarBoardSize.search)
            LookIconButton(symbol: "gearshape", label: "Settings…", boxed: true, height: MenuBarBoardSize.header, action: actions.openSettings)
                .help("Settings…")
        }
        .frame(height: MenuBarBoardSize.header)
    }

    /// One strip, no label, three rows (M10): each tile opens what its board tile opens, in the window.
    private var strip: some View {
        BoardStrip(label: nil) {
            VStack(alignment: .leading, spacing: BoardLayout.gap) {
                ForEach(Array(board.rows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: BoardLayout.gap) {
                        ForEach(row) { tile in
                            BoardTile(content: tile, open: tile.target.map { target in { actions.openTarget(target) } },
                                      openFace: tile.faceTarget.map { target in { actions.openTarget(target) } })
                        }
                    }
                    // A row with a tile that can draw a bar keeps its lane under every value, as a board strip does (D231).
                    .environment(\.boardBarLane, row.contains(where: \.barLane))
                }
            }
        }
    }
}

/// The Top apps list (M7): a plain list under the strip, name, CPU and memory, busiest first; a row opens the app in the window. Until
/// the popover's own sample, the list's measuring mark holds its rows' room.
private struct MenuBarBoardApps: View {
    let apps: [PopoverProcessRow]?
    let rows: Int
    let open: (String) -> Void
    /// A row's Quit (M34); nil draws none.
    let quit: ((PopoverProcessRow) -> Void)?
    let quitHeld: String?
    let visit: Int
    let pointed: String?
    @State private var held: [PopoverProcessRow]?
    @State private var hovering = false
    @State private var focused: String?

    /// Holds the rows as they stand while the pointer or the keyboard is on the list, and lets them move once both have left.
    private func hold() {
        guard quit != nil, hovering || focused != nil else {
            held = nil
            return
        }
        if held == nil { held = apps.map { Array($0.prefix(rows)) } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: MenuBarBoardSize.rowGap) {
            columns {
                Text("Top apps").font(.scaled(.label, .title)).foregroundStyle(Theme.Look.Board.value).accessibilityAddTraits(.isHeader)
            } cpu: {
                Text("CPU").accessibilityHidden(true)
            } memory: {
                Text("Memory").accessibilityHidden(true)
            }
            .font(.scaled(.body))
            .foregroundStyle(Theme.Look.Board.caption)
            .frame(height: MenuBarBoardSize.listTitle)
            if let apps {
                ForEach(MenuBarBoardHold.rows(held, now: Array(apps.prefix(rows)))) { row in
                    MenuBarBoardAppRow(row: row, quit: row.quitKey == nil ? nil : quit.map { quit in { quit(row) } }, quitHeld: quitHeld,
                                       pointed: row.id == pointed, focus: { on in
                        if on { focused = row.id } else if focused == row.id { focused = nil }
                        hold()
                    }) {
                        open(row.id)
                    }
                }
            } else {
                SidebarRunningMark()
                    .frame(maxWidth: .infinity)
                    .frame(height: max(0, MenuBarBoardSize.list(rows: rows) - MenuBarBoardSize.listTitle - MenuBarBoardSize.rowGap))
                    .accessibilityElement(children: .ignore).accessibilityLabel("Measuring apps")
            }
        }
        .frame(height: MenuBarBoardSize.list(rows: rows), alignment: .top)
        // The gaps between rows belong to the list too.
        .contentShape(Rectangle())
        .onHover { on in
            hovering = on
            hold()
        }
        // The pointer can be waiting here before the first sample, with no later event to hold on.
        .onChange(of: apps == nil) { hold() }
        // The popover can close under the pointer, with no exit: every open starts with the list as it is.
        .onChange(of: visit) {
            hovering = false
            focused = nil
            held = nil
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Top apps")
    }
}

/// The list's one grid: the name's column (with its icon in a row), CPU and Memory right-aligned, so the column names share the values'
/// right edges.
private func columns<Name: View, CPU: View, Memory: View>(@ViewBuilder name: () -> Name, @ViewBuilder cpu: () -> CPU,
                                                         @ViewBuilder memory: () -> Memory) -> some View {
    HStack(spacing: Theme.Space.s2) {
        name().frame(maxWidth: .infinity, alignment: .leading)
        cpu().lineLimit(1).frame(width: MenuBarBoardSize.cpuColumn, alignment: .trailing)
        memory().lineLimit(1).frame(width: MenuBarBoardSize.memoryColumn, alignment: .trailing)
    }
}

/// One app. With `quit`, the pointer or keyboard focus shows its Quit at the end of the name's column, as the board's CPU popover does; it
/// asks first, and VoiceOver offers it as an action on the row.
private struct MenuBarBoardAppRow: View {
    let row: PopoverProcessRow
    let quit: (() -> Void)?
    /// Why Quit cannot act now; it dims and says so.
    let quitHeld: String?
    let pointed: Bool
    /// The keyboard focus came to the row or its Quit, or left both.
    let focus: (Bool) -> Void
    let open: () -> Void
    @State private var hovering = false
    @State private var rowFocused = false
    @State private var quitFocused = false

    private var lit: Bool { hovering || pointed }
    private var showsQuit: Bool { quit != nil && (lit || rowFocused || quitFocused) }

    var body: some View {
        columns {
            HStack(spacing: Theme.Space.s2) {
                StatsRowIconView(icon: PopoverSearchLayout.icon(row.icon), size: MenuBarBoardSize.icon)
                // An app's name is the Mac's, not the app's to choose (menu bar spec, inferred).
                Text(row.name).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.value).lineLimit(1).mayCutOff()
            }
            .padding(.trailing, showsQuit ? MenuBarBoardSize.quit : 0)
        } cpu: {
            Text(row.cpu).font(Theme.number(.label, .value)).foregroundStyle(Theme.Look.Board.value)
        } memory: {
            Text(row.memory).font(Theme.number(.label, .value)).foregroundStyle(Theme.Look.Board.value)
        }
        .frame(height: MenuBarBoardSize.row)
        .background(lit ? Theme.Look.Board.popoverRowHover : .clear,
                    in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius, style: .continuous))
        .contentShape(Rectangle())
        .help(row.name)
        .accessibilityElement(children: .ignore).accessibilityLabel("\(row.name), CPU \(row.cpu), memory \(row.memory)")
        .accessibilityActions {
            if let quit, quitHeld == nil { Button(AppQuitLabel.spoken(for: row.name), action: quit) }
        }
        .statsActivatable(cornerRadius: Theme.Look.Board.rowRadius, focusShown: { rowFocused = $0 }) { open() }
        .handCursor()
        // Over the row's own click, so Quit never opens the window as well.
        .overlay(alignment: .trailing) {
            if let quit { quitButton(quit) }
        }
        .onHover { hovering = $0 }
        .onChange(of: rowFocused || quitFocused) { _, on in focus(on) }
    }

    private func quitButton(_ quit: @escaping () -> Void) -> some View {
        Text(AppQuitLabel.bare).font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.Board.value).lineLimit(1).fixedSize()
            .padding(.horizontal, Theme.Space.s2).padding(.vertical, Theme.Space.s1)
            .background(quitFocused ? Theme.Look.Board.quitFillHover : Theme.Look.Board.quitFill, in: Capsule())
            .contentShape(Capsule())
            .statsActivatable(cornerRadius: MenuBarBoardSize.row / 2, focusShown: { quitFocused = $0 }, action: quit)
            .handCursor()
            .disabled(quitHeld != nil)
            // Held, it still takes the click, so a press on it never opens the row under it.
            .overlay { if quitHeld != nil { Color.clear.contentShape(Capsule()).onTapGesture {} } }
            .help(quitHeld ?? AppQuitLabel.spoken(for: row.name))
            .opacity(showsQuit ? (quitHeld == nil ? 1 : Theme.Look.Board.dimmedFigure) : 0)
            .accessibilityHidden(true)
            .padding(.trailing, MenuBarBoardSize.cpuColumn + MenuBarBoardSize.memoryColumn + 2 * Theme.Space.s2)
    }
}

/// The footer: `Normal` with its green check (M22), or the worst active warning as the board's chip in its tone (M13, M21), never a
/// button; then `Open TinySift`. Quit stays in the status item's right-click menu (FU65).
private struct MenuBarBoardFooter: View {
    let pill: PopoverStatePill
    let open: () -> Void

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            state.help(pill.detail)
            Spacer(minLength: 0)
            // No side padding: the words end on the tiles' right edge, as the gear above them does.
            Text("Open TinySift").font(.scaled(.body, .value)).foregroundStyle(Theme.Look.Board.action).lineLimit(1).fixedSize()
                .frame(height: MenuBarBoardSize.footer)
                .statsActivatable(cornerRadius: Theme.Look.Board.rowRadius) { open() }
                .handCursor()
                .accessibilityElement(children: .ignore).accessibilityLabel("Open TinySift").accessibilityAddTraits(.isButton)
        }
        .frame(height: MenuBarBoardSize.footer)
    }

    @ViewBuilder private var state: some View {
        if pill.severity == .normal {
            HStack(spacing: Theme.Space.s2) {
                Image(systemName: "checkmark.circle.fill").font(.icon(.small)).foregroundStyle(Theme.Look.ok)
                Text(pill.text).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
            }
            .accessibilityElement(children: .ignore).accessibilityLabel(pill.text)
        } else {
            // The board's chip (`BoardChipView`): a 6 pt dot and the words in the tone, on its wash, no rim.
            HStack(spacing: Theme.Space.s2) {
                Circle().fill(pill.severity.lookInk).frame(width: BoardLayout.captionDot, height: BoardLayout.captionDot)
                Text(pill.text).font(.scaled(.body, .value)).foregroundStyle(pill.severity.lookInk).lineLimit(1)
            }
            .padding(.horizontal, Theme.Space.s3)
            .frame(height: LookToolbarLayout.control)
            .background(pill.severity == .critical ? Theme.critical.fill : Theme.Look.warningWash, in: Capsule())
            .accessibilityElement(children: .ignore).accessibilityLabel(pill.detail)
        }
    }
}
