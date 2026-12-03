import SwiftUI
import TinyEngine

/// The detail panel a page lays over its right side (PO1, SP87): one app, background process or `×N` fold, every process of it, and the
/// actions in sight. A page shows it in an overlay at `StatsDetailPanelLayout.width`, aligned to the trailing edge with the page's inset,
/// and puts nothing else in that column; the grid underneath keeps its columns and holds its order while this is open.
///
/// - `opened`: the group the user clicked, as it was then. It fixes the process the panel is bound to (PID plus start time).
/// - `page`: which measure leads (`.cpu` or `.memory`).
/// - `groups`: what the page draws its tiles from (without the processes an agent session owns).
/// - `onClose`: the × and Esc. Another tile switches the panel by passing another `opened`.
struct StatsDetailPanel: View {
    let opened: AppGroup
    let page: PopoverLead
    let state: AppState
    /// The groups the page draws its tiles from: the panel's lines are the processes of the one that holds the bound process now.
    let groups: [AppGroup]
    var onClose: () -> Void

    var body: some View {
        let bound = RAMGroupActions.main(of: opened)?.identity
        // The group that holds the bound process now: its lines follow it into a fold that formed or broke (SP86).
        // Its figures are the panel's own PID reads where it has them (SP96), the last list read's otherwise.
        let current = bound.flatMap { id in groups.first { $0.members.contains { $0.identity == id } } }.map { state.withDetailReads($0) }
        let shown = current ?? opened
        let model = StatsDetailPanelModel.make(opened: opened, current: current, page: page, cpu: state.cpuSeries(of: shown),
                                               memory: state.memorySeries(of: shown), totalMemory: state.systemUsage?.memoryTotalBytes,
                                               ports: RAMGroupActions.ports(of: shown, in: state), live: state.detailProcesses)
        // The four-cluster panel (PD-U07).
        ProcessDetailClustersView(model: .app(model, group: shown, roles: state.detailRoles, cpu: state.cpuSeries(of: shown),
                                              memory: state.memorySeries(of: shown), totalMemory: state.systemUsage?.memoryTotalBytes,
                                              browser: BrowserBundle.isBrowser(shown.bundlePath),
                                              cores: Int(state.systemUsage?.logicalCores ?? 0)),
                                  cpuSeries: state.cpuSeries(of: shown),
                                  perform: { StatsDetailActions.perform($0, opened: opened, current: current, state: state) },
                                  performLine: { StatsDetailActions.perform($0, line: $1, state: state) }, onClose: onClose)
    }
}

extension View {
    /// Lays the detail panel over the right of a page (PO1, SP87) while `isOpen`: the page underneath keeps its size and its columns. A
    /// click outside the panel closes it (`DetailPanelOutsideClick`).
    func statsDetailOverlay<Panel: View>(isOpen: Bool, @ViewBuilder panel: () -> Panel) -> some View {
        overlay(alignment: .trailing) {
            if isOpen { panel().zIndex(2) }
        }
        .detailPanelClicks(isOpen: isOpen)
    }
}

/// The panel's list of processes (or, for a repo, sessions): a heading with the measure, one line each with its lone `⋯`.
struct StatsDetailProcessList: View {
    let noun: String
    let measureHeader: String
    let lines: [StatsDetailLine]
    let perform: (StatsDetailLineAction, StatsDetailLine) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(verbatim: "\(noun) · \(lines.count)")
                Spacer(minLength: 0)
                Text(verbatim: measureHeader)
            }
            .font(.scaled(.caption, weight: .semibold)).foregroundStyle(Theme.Look.ink2).accessibilityHidden(true)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(lines) { line in
                        StatsDetailLineRow(line: line, perform: { perform($0, line) })
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize).frame(minHeight: 60)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// Reveal in Finder on one line, Force Quit and Quit under it (SP90); an ended process says so and offers nothing.
struct StatsDetailActionBar: View {
    let title: String
    let ended: Bool
    let quiet: [StatsDetailAction]
    let strong: [StatsDetailAction]
    let perform: (StatsDetailAction) -> Void

    var body: some View {
        VStack(spacing: Theme.Space.s2) {
            if ended {
                Text(verbatim: StatsDetailPanelModel.endedNote).font(.scaled(.caption)).foregroundStyle(Theme.textMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !quiet.isEmpty { buttons(quiet, height: 28) }
            if !strong.isEmpty { buttons(strong, height: 32) }
        }
    }

    private func buttons(_ actions: [StatsDetailAction], height: CGFloat) -> some View {
        HStack(spacing: Theme.Space.s2) {
            ForEach(actions, id: \.self) { action in
                StatsDetailButton(title: action.title, tone: Self.tone(action), height: height, label: label(action)) { perform(action) }
            }
        }
    }

    private static func tone(_ action: StatsDetailAction) -> StatsDetailButton.Tone {
        switch action {
        case .quit, .quitAll, .endSession, .endAll: .quit
        case .forceQuit, .forceQuitAll: .force
        case .revealInFinder, .openFolder, .copyPath: .quiet
        }
    }

    /// What VoiceOver reads: the verb and what it reaches.
    private func label(_ action: StatsDetailAction) -> String {
        switch action {
        case .quit, .forceQuit, .revealInFinder, .openFolder, .endSession: "\(action.title) \(title)"
        case .copyPath: "Copy path of \(title)"
        case .quitAll(let count), .forceQuitAll(let count): "\(action.title) \(title) processes, \(count) of them"
        case .endAll(let count): "End all \(count) idle sessions in \(title)"
        }
    }
}

/// One process of the tile: name with its `helper` tag, PID and figure, and the lone `⋯` at the end (SP88).
private struct StatsDetailLineRow: View {
    let line: StatsDetailLine
    let perform: (StatsDetailLineAction) -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(verbatim: line.name).lineLimit(1).truncationMode(.tail).padding(.leading, CGFloat(line.depth) * 12)
                    if line.isHelper {
                        Text(verbatim: "helper").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2).fixedSize()
                            .help("macOS runs it for this app")
                    }
                }
                .font(.scaled(.body))
                HStack(spacing: Theme.Space.s1) {
                    Text(verbatim: "PID \(line.pid) ·")
                    Text(verbatim: line.figure).foregroundStyle(Theme.text).numerals()
                }
                .padding(.leading, CGFloat(line.depth) * 12)
                .font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2).monospacedDigit()
            }
            Spacer(minLength: Theme.Space.s2)
            if let note = line.note {
                Text(verbatim: note).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2).fixedSize()
            } else if !line.actions.isEmpty {
                StatsDetailLineMenu(line: line, perform: perform)
            }
        }
        .padding(Theme.Space.s1).frame(minHeight: 42)
        .background(hovering ? Theme.Soft.hover : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
        .onHover { hovering = $0 }
        .quitDraggable(line.isLive ? (line.isApp ? .app(line.identity) : .line(line.identity)) : nil)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(line.name)\(line.isHelper ? ", helper" : ""), PID \(line.pid), \(line.figure)")
    }
}

/// The `⋯` at the end of a line: no box around it, a faint round fill on hover, and a small popover with Quit, Force Quit and Copy PID.
/// A process core refuses offers Copy PID only, and says why.
private struct StatsDetailLineMenu: View {
    let line: StatsDetailLine
    let perform: (StatsDetailLineAction) -> Void
    @State private var open = false
    @State private var hovering = false

    var body: some View {
        Image(systemName: "ellipsis").font(.icon(.small, weight: .semibold))
            .foregroundStyle(hovering || open ? Theme.text : Theme.Look.ink2)
            .frame(width: 26, height: 26).background(hovering || open ? Theme.Selection.quietHover : .clear, in: Circle())
            .onHover { hovering = $0 }
            .statsActivatable(cornerRadius: 13) { open.toggle() }
            .accessibilityLabel("Actions for \(line.name), PID \(line.pid)")
            .popover(isPresented: $open, arrowEdge: .bottom) { menu.lookPresentationSurface(.floating(.sheet)) }
    }

    private var menu: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: line.name).font(.scaled(.body, weight: .semibold)).lineLimit(1).truncationMode(.tail)
            Text(verbatim: "PID \(line.pid) · \(line.figure)").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2)
                .padding(.bottom, Theme.Space.s1)
            if let refusal = line.refusal {
                Text(verbatim: refusal).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(line.actions, id: \.self) { action in
                StatsDetailButton(title: action.title, tone: tone(action), height: 28, label: "\(action.title) \(line.name), PID \(line.pid)") {
                    open = false
                    perform(action)
                }
            }
        }
        .padding(Theme.Space.s3).frame(width: 210)
        .accessibilityElement(children: .contain).accessibilityLabel("\(line.name), PID \(line.pid)")
    }

    private func tone(_ action: StatsDetailLineAction) -> StatsDetailButton.Tone {
        switch action {
        case .quit, .end: .quit
        case .forceQuit: .force
        case .copyPID: .quiet
        }
    }
}

/// The panel's button: quiet on the soft fill, Quit and Force Quit in their muted colours with white text (SP90), the hand over it, a
/// tint for keyboard focus and no ring.
struct StatsDetailButton: View {
    enum Tone { case quiet, quit, force }
    let title: String
    let tone: Tone
    let height: CGFloat
    let label: String
    /// A button that cannot act now (a move is running): dimmed, and a click does nothing.
    var enabled = true
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        lookFace
    }

    /// The new look's face at its one height: Quit and Force Quit keep their muted colours on it.
    private var lookFace: some View {
        let fill: Color? = switch tone {
        case .quiet: nil
        case .quit: Theme.quitFill
        case .force: Theme.forceQuitFill
        }
        return LookButtonFace(fill: fill, lively: true, enabled: enabled, fills: true) { Text(verbatim: title).lineLimit(1) }
            .modifier(LookActivation<Int>(enabled: enabled, offIsButton: true, action: action))
            .accessibilityLabel(label)
    }
}
