import SwiftUI

// The Agents page's Sessions card (LV-P1, LV-C1, LV-C3, LV-C4;
// owner items 13, 18 and 20). Mock, `nAgents`: a card
// whose head carries `about X GB back` and `End Idle Sessions…`, a Session / Status / CPU list in one column and, with nothing to
// list, an empty box. The rows keep what the app has: the tools' marks, idle time in the last column, the dimmed idle repo, the
// `N above one core` pill, the ended rows and `+N more ended`; a click opens the repo's panel, a drag goes to Drop to quit.
//
// Public API
//   LookAgentsSessionsCard(model:empty:endIdle:isOpen:open:settings:)   the card; `empty` says what an empty list is (no sessions,
//                                                                      waiting for a sample, every tool switched off)
//   LookAgentsEmpty                                                     the three empty boxes

/// What the card says when it has no row.
enum LookAgentsEmpty: Equatable {
    /// A current sample found nothing running; the caption names the tools that are on.
    case none(String)
    case waiting
    /// Every tool is switched off (owner item 20): the box names the tools and the way to the switches.
    case off

    static let noSessions = "No live sessions"
    static let offTitle = "Agents are switched off"

    /// `Claude Code, Codex, Antigravity and OpenCode`, in the tools' fixed order.
    static var toolNames: String {
        let names = AgentTool.allCases.map(\.displayName)
        return names.dropLast().joined(separator: ", ") + " and " + (names.last ?? "")
    }
}

struct LookAgentsSessionsCard: View {
    let model: AgentsSessionsModel
    let empty: LookAgentsEmpty
    let endIdle: () -> Void
    /// The repo whose panel is open: its row stays selected.
    let isOpen: (AgentsSessionRow) -> Bool
    let open: (AgentsSessionRow) -> Void
    let settings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            head
            if model.cells.isEmpty {
                LookAgentsEmptyBox(empty: empty, settings: settings)
            } else {
                columns
                ForEach(Array(model.cells.enumerated()), id: \.element.id) { index, item in cell(item, striped: index.isMultiple(of: 2)) }
                if model.moreEnded > 0 {
                    Text("+\(model.moreEnded) more ended").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
                        .frame(maxWidth: .infinity, minHeight: LookAgentsLayout.rowHeight, alignment: .trailing)
                        .padding(.horizontal, Theme.Space.s2)
                }
            }
        }
        .padding(Theme.Space.s3)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .lookCard()
    }

    private var head: some View {
        HStack(spacing: Theme.Space.s2) {
            Text("Sessions").font(.scaled(.groupTitle, .title)).foregroundStyle(Theme.Look.ink).accessibilityAddTraits(.isHeader)
            Spacer(minLength: Theme.Space.s2)
            if let back = model.back {
                Text(back).font(.scaled(.caption)).numerals().foregroundStyle(Theme.Look.ink3).lineLimit(1)
            }
            LookButton(title: "End Idle Sessions…", height: Theme.LookSize.smallControl, action: endIdle).disabled(!model.canEnd)
        }
        .frame(minHeight: Theme.LookSize.smallControl)
    }

    /// The list's column titles (mock `.trh`); the last column is the CPU of a working repo and the idle time of an idle one.
    private var columns: some View {
        HStack(spacing: Theme.Space.s2) {
            Text("Session").frame(maxWidth: .infinity, alignment: .leading).padding(.leading, LookAgentsLayout.marksWidth + Theme.Space.s2)
            Text("Status").frame(width: LookAgentsLayout.statusWidth, alignment: .trailing)
            Text("CPU · idle").frame(width: LookAgentsLayout.lastWidth, alignment: .trailing)
        }
        .font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
        .padding(.horizontal, Theme.Space.s2).frame(height: LookAgentsLayout.headerHeight)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func cell(_ cell: AgentsSessionCell, striped: Bool) -> some View {
        switch cell {
        case .repo(let row):
            LookAgentsRepoRow(row: row, isOpen: isOpen(row), striped: striped, open: { open(row) }).quitDraggable(.repo(row.id))
        case .ended(let row):
            LookAgentsEndedRow(row: row)
        }
    }
}

/// One repo: the tools' marks, its name with the warning when a session stays above one core, the counts and the last figure.
private struct LookAgentsRepoRow: View {
    let row: AgentsSessionRow
    let isOpen: Bool
    /// An odd row of the list, one step lighter (mock `.tr:nth-child(odd)`, `Theme.Look.stripe`).
    var striped = false
    let open: () -> Void
    @State private var hovering = false
    @Environment(\.lookMaterial) private var material

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            HStack(spacing: Theme.Space.s1) {
                ForEach(row.tools, id: \.self) { ToolLogo(tool: $0, size: Theme.LookSize.logo, brand: true) }
            }
            .frame(width: LookAgentsLayout.marksWidth, alignment: .leading).accessibilityHidden(true)
            LookNameBeforeStateColumn {
                Text(verbatim: row.name).font(.scaled(.base, .text)).lineLimit(1).truncationMode(.tail)
                    .foregroundStyle(row.dimmed ? Theme.Look.ink2 : Theme.Look.ink)
                if let pill = row.pillText { pillView(pill) }
            }
            status.frame(width: LookAgentsLayout.statusWidth, alignment: .trailing)
            MarkedFigureText(row.last, mark: row.lastMark, quiet: Theme.Look.ink3).font(.scaled(.caption)).numerals().lineLimit(1)
                .foregroundStyle(row.dimmed ? Theme.Look.ink3 : Theme.Look.ink2)
                .frame(width: LookAgentsLayout.lastWidth, alignment: .trailing)
        }
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: LookAgentsLayout.rowHeight)
        .background {
            let shape = RoundedRectangle(cornerRadius: Theme.Radius.listRow)
            if isOpen {
                shape.fill(LinearGradient(colors: [Theme.Look.pickRowLeading, Theme.Look.pickRowTrailing], startPoint: .leading, endPoint: .trailing))
                    .overlay(alignment: .leading) { LookPickBar() }
            } else if hovering {
                shape.fill(Theme.Look.hover)
            } else if striped {
                shape.fill(Theme.Look.stripe)
            }
        }
        .onHover { hovering = $0 }
        .statsActivatable(cornerRadius: Theme.Radius.listRow, focusTint: Theme.Look.focus(material), action: open)
        .keepsDetailPanelOpen()
        .help(row.pillText.map { "\(row.name), \($0)" } ?? row.name)
        .accessibilityElement(children: .ignore).accessibilityLabel(row.spoken)
        .accessibilityAddTraits(isOpen ? [.isSelected, .isButton] : .isButton)
        .accessibilityAction(.default, open)
    }

    /// The warning state beside the name: its icon and words in the state colour (LV-C4). The name has the room first; a pill that does not
    /// fit after it keeps its icon and the words go to the row's help (1024 pt window).
    private func pillView(_ text: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Space.s1) {
                LookStateIcon(severity: .warning)
                Text(verbatim: text).font(.scaled(.caption)).foregroundStyle(Theme.Look.warning).lineLimit(1)
            }
            .fixedSize()
            LookStateIcon(severity: .warning)
        }
    }

    /// A dot in the Agents tone leads a repo with a working session, then the counts; a repo whose only sessions are the ones above one
    /// core has no counts left (its pill says them), and so no dot.
    @ViewBuilder private var status: some View {
        if !row.words.isEmpty {
            HStack(spacing: Theme.Space.s2) {
                if row.working > 0 { Circle().fill(LookAgentsSummary.working).frame(width: LookLegend.dot, height: LookLegend.dot) }
                Text(verbatim: row.words).font(.scaled(.base)).foregroundStyle(row.dimmed ? Theme.Look.ink3 : Theme.Look.ink).lineLimit(1)
            }
        }
    }
}

/// A session of this run that ended: the name, `ended` and when, quiet and without a click.
private struct LookAgentsEndedRow: View {
    let row: AgentsEndedRow

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            Color.clear.frame(width: LookAgentsLayout.marksWidth)
            Text(verbatim: row.name).font(.scaled(.base)).lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading)
            Text("ended").font(.scaled(.caption)).frame(width: LookAgentsLayout.statusWidth, alignment: .trailing)
            Text(verbatim: row.when).font(.scaled(.caption)).numerals().lineLimit(1).frame(width: LookAgentsLayout.lastWidth, alignment: .trailing)
        }
        .foregroundStyle(Theme.Look.ink3)
        .padding(.horizontal, Theme.Space.s2).frame(height: LookAgentsLayout.rowHeight)
        .help(row.name)
        .accessibilityElement(children: .ignore).accessibilityLabel("\(row.name), ended \(row.when)")
    }
}

/// The card's empty box (mock `emptyBox`): the page's icon, a line, and for switched-off tools the button to their switches.
struct LookAgentsEmptyBox: View {
    let empty: LookAgentsEmpty
    let settings: () -> Void

    var body: some View {
        VStack(spacing: Theme.Space.s2) {
            Image(systemName: StatsPagesSwitch.agentsSymbol).font(.icon(.large)).accessibilityHidden(true)
            Text(title).font(.scaled(.base)).multilineTextAlignment(.center)
            if let caption {
                Text(caption).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if empty == .off { LookButton(title: LookAgentsMenu.settings, action: settings).padding(.top, Theme.Space.s1) }
        }
        .foregroundStyle(Theme.Look.ink2)
        .frame(maxWidth: .infinity, minHeight: LookAgentsLayout.emptyHeight)
        .accessibilityElement(children: empty == .off ? .contain : .combine)
    }

    private var title: String {
        switch empty {
        case .none: LookAgentsEmpty.noSessions
        case .waiting: LookAgentsStatus.waiting
        case .off: LookAgentsEmpty.offTitle
        }
    }

    private var caption: String? {
        switch empty {
        case .none(let line): line
        case .waiting: nil
        case .off: "\(LookAgentsEmpty.toolNames) are all off, so no session or limit is read."
        }
    }
}
