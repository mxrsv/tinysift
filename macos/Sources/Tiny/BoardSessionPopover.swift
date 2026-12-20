import SwiftUI
import TinyEngine

// An agent session's popover (spec 2026-12-13-widget-board, track C item 5: D27, D127, D133, D134): under an AGENTS session tile on the
// board, or under a session line of the Agents sheet, in the CPU popover's recipe (DESIGN.md › Board › Interaction recipes). Dark only.
// Behind `SessionPopoverSwitch`.
//
// Public API
//   BoardSessionPopoverView(model:...)       the header, the cores, Ran, Cost, Memory, Ports, PID and Parent, the top five processes, the footer
//   BoardSessionPopoverView.Actions          what its controls do: close, Quit…, Open Folder, Copy Path
//   BoardSessionPopoverHost(state:id:...)    the popover on the window's live readings, the session bound by its root's PID plus start time

struct BoardSessionPopoverView: View {
    /// What the controls do. Each closes the popover first; Quit… only asks (`ConfirmDialog` through `ActionState`).
    struct Actions {
        var close: () -> Void = {}
        var quit: () -> Void = {}
        var openFolder: () -> Void = {}
        var copyPath: () -> Void = {}
    }

    static let quitTitle = "Quit…"
    static let openFolderTitle = "Open Folder"
    static let copyPathTitle = "Copy Path"

    let model: BoardSessionPopover
    var actions = Actions()
    /// A scene shows one row as under the pointer.
    var pointedRow: String?

    var body: some View {
        VStack(alignment: .leading, spacing: BoardLayout.Popover.gap) {
            header
            figure
            if !model.ended {
                stats
                if !model.ports.isEmpty { ports }
                if !model.facts.isEmpty { facts }
                processes
                footer
            }
        }
        .padding(BoardLayout.Popover.inset)
        .frame(width: BoardLayout.Popover.width, alignment: .leading)
        .background(Theme.Look.Board.popover)
        .environment(\.colorScheme, .dark)
    }

    /// The tool's logo, the session's folder and its branch in the quiet word the CPU popover gives its chip, and the round close.
    private var header: some View {
        HStack(spacing: Theme.Space.s2) {
            ToolLogo(tool: model.tool, size: TypeScale.Icon.medium.rawValue * TypeScale.factor).accessibilityHidden(true)
            HStack(spacing: Theme.Space.s2) {
                // A folder's and a branch's names are not the app's to choose (`CutText.swift`).
                // Neither takes the other's room: a long folder and a long branch both keep their ends, cut in the middle.
                Text(model.title).font(.scaled(.lead, .title)).foregroundStyle(Theme.Look.Board.value).lineLimit(1).truncationMode(.middle)
                    .mayCutOff()
                if let branch = model.branch {
                    Text(branch).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1).truncationMode(.middle).mayCutOff()
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(model.subtitle)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Theme.Space.s2)
            // Esc closes a popover on its own; the round button is the CPU popover's.
            BoardSheetButton(symbol: "xmark", label: "Close", size: BoardLayout.Popover.close, action: actions.close).help("Close")
        }
    }

    private var figure: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            if !model.ended {
                Text(model.figure).font(.scaled(.figure, .title)).numerals().foregroundStyle(Theme.Look.Board.value)
            }
            Text(model.caption).font(.scaled(.body)).monospacedDigit().foregroundStyle(Theme.Look.Board.caption)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.spokenFigure)
    }

    /// Ran, Cost and Memory side by side, each value over its name, as the Processes sheet's level writes its stats.
    private var stats: some View {
        HStack(alignment: .top, spacing: Theme.Space.s4) {
            ForEach(model.stats, id: \.label) { stat in
                VStack(alignment: .leading, spacing: Theme.Space.s1 / 2) {
                    Text(stat.value).font(.scaled(.label, .value)).numerals().foregroundStyle(Theme.Look.Board.value).lineLimit(1)
                    Text(stat.label).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(stat.label) \(stat.value)")
            }
        }
    }

    /// The ports its processes listen on, each a `:<port> ↗` chip that opens localhost in the browser, as on the Processes sheet.
    private var ports: some View {
        HStack(spacing: Theme.Space.s2) {
            Text("Ports").font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).fixedSize()
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Space.s2) { ForEach(model.ports, id: \.self) { PortChip(port: $0) } }
                HStack(spacing: Theme.Space.s2) {
                    ForEach(model.ports.prefix(3), id: \.self) { PortChip(port: $0) }
                    Text("+\(model.ports.count - 3)").font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).fixedSize()
                }
            }
        }
    }

    /// PID and Parent on one line, each name in caption gray before its value.
    private var facts: some View {
        HStack(spacing: Theme.Space.s4) {
            ForEach(model.facts, id: \.label) { fact in
                HStack(spacing: Theme.Space.s1) {
                    Text(fact.label).foregroundStyle(Theme.Look.Board.caption).fixedSize()
                    // A parent's process name is not the app's to choose (`CutText.swift`).
                    Text(fact.value).foregroundStyle(Theme.Look.Board.label).lineLimit(1).truncationMode(.middle).mayCutOff()
                }
                .accessibilityElement(children: .combine)
            }
        }
        .font(.scaled(.caption)).monospacedDigit()
    }

    private var processes: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            HStack {
                Text(BoardSessionPopover.topProcesses).accessibilityAddTraits(.isHeader)
                Spacer(minLength: Theme.Space.s2)
                Text(BoardSessionPopover.unit).accessibilityHidden(true)
            }
            .font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.Board.caption)
            .padding(.trailing, Theme.Space.s2)
            ForEach(model.rows) { row in
                BoardPopoverRowView(row: row, pointed: pointedRow == row.id) {}
                    .accessibilityLabel("\(row.name), \(row.figure) \(BoardSessionPopover.unit)")
            }
            if let more = model.moreWords {
                Text(more).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).padding(.leading, Theme.Space.s2)
            }
        }
    }

    /// Open Folder and Copy Path as the CPU popover's System Blue links, then Quit… at its own width at the trailing edge, in the quiet
    /// gray of a button that asks first. A Quit… that cannot act says why above the footer instead, never a press that does nothing.
    private var footer: some View {
        VStack(alignment: .trailing, spacing: Theme.Space.s2) {
            if let note = model.quitNote {
                Text(note).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            HStack(spacing: Theme.Space.s3) {
                if model.folder {
                    link(Self.openFolderTitle, action: actions.openFolder)
                    link(Self.copyPathTitle, action: actions.copyPath)
                }
                Spacer(minLength: 0)
                BoardPopoverButton(title: Self.quitTitle, filled: false, action: actions.quit)
                    .disabled(!model.quits)
                    .help(model.quitNote ?? "Quit \(model.title)…")
                    .accessibilityLabel("Quit \(model.title)…")
            }
        }
    }

    private func link(_ title: String, action: @escaping () -> Void) -> some View {
        Text(title).font(.scaled(.label, .value)).foregroundStyle(Theme.Look.Board.action).lineLimit(1).fixedSize()
            .statsActivatable(cornerRadius: Theme.Radius.control, action: action)
            .handCursor()
            .accessibilityAddTraits(.isButton)
    }
}

/// The popover on the window's live readings (D127): the session found by its id in each sample, its last live copy kept so one that ends
/// while it is open says so, and the popover closing when the board has nothing to show (Agents off, its tool off). A board that only
/// waits for a sample keeps what it showed (`AgentsPanelKeep`). Every action is bound to the root's PID plus start time and only asks.
struct BoardSessionPopoverHost: View {
    let state: AppState
    let id: String
    /// The name the line shows (`tinysift (2)`); nil takes the session's own label, as the tile does.
    var label: String?
    let close: () -> Void
    @State private var lastLive: AgentSession?
    @State private var keep = AgentsPanelKeep()

    var body: some View {
        let now = state.sampledAt.map { _ in Date() } ?? Date()
        let board = AgentsBoardModel(state.agentsBoardInputs(held: nil, locked: false, now: now))
        let opened = state.agentSessions.first { $0.id == id } ?? lastLive
        let panel = keep.shown(fresh: opened.flatMap { state.agentsSessionPanel(board, opened: $0, now: now) }, waiting: board.waiting)
        let closes = AgentsPanelKeep.closes(open: .session(id), shown: panel, waiting: board.waiting)
        ZStack {
            if let panel, let opened {
                BoardSessionPopoverView(model: state.boardSessionPopover(panel, opened: opened, board: board, label: label), actions: actions(opened))
            }
        }
        .onChange(of: state.sampledAt, initial: true) {
            if let live = state.agentSessions.first(where: { $0.id == id }) { lastLive = live }
        }
        .onChange(of: closes, initial: true) { if closes { close() } }
    }

    private func actions(_ session: AgentSession) -> BoardSessionPopoverView.Actions {
        func run(_ action: BoardSessionPopoverActions.Action) {
            close()
            BoardSessionPopoverActions.perform(action, session: session, state: state)
        }
        return BoardSessionPopoverView.Actions(close: close, quit: { run(.quit) }, openFolder: { run(.openFolder) }, copyPath: { run(.copyPath) })
    }
}
