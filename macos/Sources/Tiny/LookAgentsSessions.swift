import SwiftUI

// The Agents page's Sessions card (LV-C1, LV-C3, LV-C4; owner items 13, 18 and 20; mock 2026-12-06 agents-page-axis, decision 4). Its
// head carries `about X GB back` and `End Idle Sessions…`; under it a sunk well holds the column titles, one raised tile per repo, and
// the ended sessions flat on the well after them. A repo's tile: the expand chevron, the folder's mark, the name (with the
// `N above one core` pill), the status (a dot while anything works, then the counts), CPU or idle time, RAM, and Review, which opens the
// repo's panel. Only the chevron and Review act: the tile itself is not a button, so its body can be dragged to Drop to quit. Every repo starts
// expanded and lists its sessions under the name, view only; the chevron folds it. With the panel open the CPU · idle and RAM columns step aside.
//
// Public API
//   LookAgentsSessionsCard(model:empty:endIdle:isOpen:open:settings:compact:collapsed:)   the card; `empty` says what an empty list
//                                                                                        is (no sessions, waiting, every tool off)
//   LookAgentsEmpty                                                                       the three empty boxes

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
    /// The repo whose panel is open: its tile stays tinted.
    let isOpen: (AgentsSessionRow) -> Bool
    let open: (AgentsSessionRow) -> Void
    let settings: () -> Void
    /// The repo panel is open: the CPU · idle and RAM columns step aside.
    var compact = false
    /// The repos that start collapsed (a scene); every repo starts expanded in the window, and one that appears later does too.
    var collapsed: Set<String> = []
    @State private var shown: Set<String>?
    /// The well's measured width; under `LookAgentsLayout.fullColumnsWidth` the CPU · idle and RAM columns step aside, panel or not.
    @State private var wellWidth: CGFloat = 0
    private var isCompact: Bool { compact || (wellWidth > 0 && wellWidth < LookAgentsLayout.fullColumnsWidth) }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            head
            if model.cells.isEmpty {
                LookAgentsEmptyBox(empty: empty, settings: settings)
            } else {
                well
            }
        }
        .padding(Theme.Space.s4)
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
                .help(model.endHelp ?? "")
        }
        .frame(minHeight: Theme.LookSize.smallControl)
    }

    private var well: some View {
        let folded = shown ?? collapsed
        return VStack(alignment: .leading, spacing: Theme.Space.s1) {
            LookAgentsColumnTitles(compact: isCompact)
            ForEach(model.repos) { row in
                let isExpanded = !folded.contains(row.id)
                LookAgentsRepoRow(row: row, isOpen: isOpen(row), expanded: isExpanded, compact: isCompact,
                                  toggle: { toggle(row.id) }, review: { self.open(row) })
                    .quitDraggable(.repo(row.id))
                if isExpanded {
                    ForEach(row.lines) { line in LookAgentsSessionLineRow(line: line, compact: isCompact) }
                }
            }
            ForEach(model.ended) { row in LookAgentsEndedRow(row: row, compact: isCompact) }
            if model.moreEnded > 0 {
                Text("+\(model.moreEnded) more ended").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
                    .frame(maxWidth: .infinity, minHeight: LookAgentsLayout.rowHeight, alignment: .trailing)
                    .padding(.horizontal, Theme.Space.s2)
            }
        }
        .padding(Theme.Space.s2)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { wellWidth = $0 }
        .background(Theme.Look.sunk, in: RoundedRectangle(cornerRadius: Theme.Radius.group))
    }

    private func toggle(_ id: String) {
        var folded = shown ?? collapsed
        if folded.contains(id) { folded.remove(id) } else { folded.insert(id) }
        shown = folded
    }
}

/// The columns every line of the well shares, so a repo, its sessions and the ended rows line up: the chevron's place, the mark, the
/// name, Status, CPU · idle and RAM (both gone while compact), and Review's place.
private struct LookAgentsColumns<Lead: View, Mark: View, Name: View, Status: View, Last: View, RAM: View, Trail: View>: View {
    let compact: Bool
    @ViewBuilder var lead: Lead
    @ViewBuilder var mark: Mark
    @ViewBuilder var name: Name
    @ViewBuilder var status: Status
    @ViewBuilder var last: Last
    @ViewBuilder var ram: RAM
    @ViewBuilder var trail: Trail

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            lead.frame(width: LookAgentsLayout.hit, height: LookAgentsLayout.hit)
            mark.frame(width: Theme.LookSize.rowMark, height: Theme.LookSize.rowMark)
            name.frame(minWidth: LookAgentsLayout.nameMinWidth, maxWidth: .infinity, alignment: .leading).layoutPriority(1)
            status.frame(minWidth: LookAgentsLayout.statusMinWidth, maxWidth: LookAgentsLayout.statusWidth, alignment: .leading)
            if !compact {
                last.frame(width: LookAgentsLayout.lastWidth, alignment: .trailing)
                ram.frame(width: LookAgentsLayout.ramWidth, alignment: .trailing)
            }
            trail.frame(width: LookAgentsLayout.hit, height: LookAgentsLayout.hit)
        }
        .padding(.horizontal, Theme.Space.s1)
        .frame(height: LookAgentsLayout.rowHeight)
    }
}

private struct LookAgentsColumnTitles: View {
    let compact: Bool

    var body: some View {
        LookAgentsColumns(compact: compact) {
            Color.clear
        } mark: {
            Color.clear
        } name: {
            Text("Repo")
        } status: {
            Text("Status")
        } last: {
            Text("CPU · idle")
        } ram: {
            Text("RAM")
        } trail: {
            Color.clear
        }
        .font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
        .frame(height: LookAgentsLayout.headerHeight)
        .accessibilityHidden(true)
    }
}

/// One repo's raised tile. The body is not a button: the chevron expands it and Review opens its panel.
private struct LookAgentsRepoRow: View {
    let row: AgentsSessionRow
    let isOpen: Bool
    let expanded: Bool
    let compact: Bool
    let toggle: () -> Void
    let review: () -> Void

    var body: some View {
        LookAgentsColumns(compact: compact) {
            LookIconButton(symbol: expanded ? "chevron.down" : "chevron.right", label: "\(expanded ? "Hide" : "Show") sessions of \(row.name)",
                           height: LookAgentsLayout.hit, action: toggle)
                .help(expanded ? "Hide sessions" : "Show sessions").keepsDetailPanelOpen()
        } mark: {
            LookAgentsFolderMark()
        } name: {
            LookNameBeforeStateColumn {
                Text(verbatim: row.name).font(.scaled(.base, .value)).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(row.dimmed ? Theme.Look.ink2 : Theme.Look.ink).help(row.name)
                if let pill = row.pillText { pillView(pill) }
            }
        } status: {
            status
        } last: {
            Text(verbatim: row.cpuIdleText).font(.scaled(.caption, .value)).numerals().lineLimit(1)
                .foregroundStyle(row.dimmed ? Theme.Look.ink3 : Theme.Look.ink2)
        } ram: {
            Text(verbatim: row.memory.text).font(.scaled(.caption)).numerals().lineLimit(1).foregroundStyle(Theme.Look.ink2)
        } trail: {
            LookIconButton(symbol: "eye", label: "Review \(row.name)", height: LookAgentsLayout.hit, action: review)
                .help("Review").keepsDetailPanelOpen()
        }
        .background(isOpen ? Theme.Look.pickFill : Theme.Look.quiet, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
        .accessibilityElement(children: .contain).accessibilityLabel(row.spoken)
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }

    /// The warning state beside the name: its icon and words in the state colour (LV-C4). The name has the room first; a pill that does not
    /// fit after it keeps its icon.
    private func pillView(_ text: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Space.s1) {
                LookStateIcon(severity: .warning)
                Text(verbatim: text).font(.scaled(.caption)).foregroundStyle(Theme.Look.warning).lineLimit(1)
            }
            .fixedSize()
            LookStateIcon(severity: .warning).help(text)
        }
    }

    /// A dot in the Agents tone leads a repo with a working session, then the counts; a repo whose only sessions are the ones above one
    /// core has no counts left (its pill says them), and so no dot.
    @ViewBuilder private var status: some View {
        if !row.words.isEmpty {
            HStack(spacing: Theme.Space.s2) {
                if row.working > 0 { Circle().fill(LookAgentsLiveCard.working).frame(width: LookLegend.dot, height: LookLegend.dot) }
                Text(verbatim: row.words).font(.scaled(.caption, .value)).foregroundStyle(row.dimmed ? Theme.Look.ink3 : Theme.Look.ink)
                    .lineLimit(1).truncationMode(.tail)
            }
        }
    }
}

/// One session of an expanded repo, view only: its tool's logo under the repo's name, the label, working or idle, CPU or idle time, RAM.
private struct LookAgentsSessionLineRow: View {
    let line: AgentsSessionLine
    let compact: Bool

    var body: some View {
        LookAgentsColumns(compact: compact) {
            Color.clear
        } mark: {
            Color.clear
        } name: {
            HStack(spacing: Theme.Space.s2) {
                ToolLogo(tool: line.tool, size: Theme.LookSize.rowMark, brand: true).accessibilityHidden(true)
                Text(verbatim: line.label).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2).lineLimit(1).truncationMode(.middle)
                    .help(line.label)
            }
        } status: {
            Text(verbatim: line.state).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
        } last: {
            Text(verbatim: line.figure).font(.scaled(.caption)).numerals().foregroundStyle(Theme.Look.ink3).lineLimit(1)
        } ram: {
            Text(verbatim: line.memory.text).font(.scaled(.caption)).numerals().foregroundStyle(Theme.Look.ink3).lineLimit(1)
        } trail: {
            Color.clear
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(line.tool.displayName), \(line.label), \(line.state), \(line.figure), \(line.memory.text)")
    }
}

/// A session of this run that ended: flat on the well, the folder's mark, the name and `Ended 3h ago`, quiet and without a click.
private struct LookAgentsEndedRow: View {
    let row: AgentsEndedRow
    let compact: Bool

    var body: some View {
        LookAgentsColumns(compact: compact) {
            Color.clear
        } mark: {
            LookAgentsFolderMark().opacity(LookRing.dim)
        } name: {
            Text(verbatim: row.name).font(.scaled(.base)).lineLimit(1).truncationMode(.middle).help(row.name)
        } status: {
            Text(verbatim: "Ended \(row.when)").font(.scaled(.caption)).numerals().lineLimit(1)
        } last: {
            Color.clear
        } ram: {
            Color.clear
        } trail: {
            Color.clear
        }
        .foregroundStyle(Theme.Look.ink3)
        .accessibilityElement(children: .ignore).accessibilityLabel("\(row.name), ended \(row.when)")
    }
}

/// A repo's mark: the folder tile. Projects have no logo of their own in the app yet, so every repo wears the same one.
private struct LookAgentsFolderMark: View {
    var body: some View {
        LookCategoryTile(symbol: "folder", size: Theme.LookSize.rowMark)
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
