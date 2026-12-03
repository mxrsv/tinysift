import SwiftUI

// The Agents page's warning card (LV-P1, LV-C4; owner item
// 16). Mock: the mock draws none, so this is the
// app's card (`AgentsWarningCard`) in the new blocks. It sits above Sessions in the left column only while a session stays above one
// core for 5 minutes (held 60 s), and the toolbar's status names it. Kept: the tool's mark, the session's name (it opens the
// session panel), its state, the CPU now, the first rows of the process tree, the ports, `Quit…` and `Force Quit…`. The state colour
// is on the figure and the icon, never on the card.
//
// Public API
//   LookAgentsWarningCard(card:isOpen:open:quit:forceQuit:)   the card; the session's panel is opened by its name

struct LookAgentsWarningCard: View {
    let card: AgentsWarningCardModel
    /// The session's panel is open: its name stays selected.
    let isOpen: Bool
    let open: () -> Void
    let quit: () -> Void
    let forceQuit: () -> Void
    @Environment(\.lookMaterial) private var material

    var body: some View {
        // Side by side while the name, the figure and the tree fit at their full size; under that width the tree goes below the head, so a
        // name and a state are never cut to make room for it (1024 pt window).
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: Theme.Space.s6) {
                VStack(alignment: .leading, spacing: Theme.Space.s3) {
                    header(fitting: true)
                    Spacer(minLength: 0)
                    footer
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                tree.frame(minWidth: LookAgentsLayout.statusWidth + LookAgentsLayout.lastWidth)
            }
            VStack(alignment: .leading, spacing: Theme.Space.s3) {
                header(fitting: false)
                tree
                footer
            }
        }
        .padding(Theme.Space.s3)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .lookCard()
        .opacity(card.phase == .ended ? LookAgentsWarningCard.endedOpacity : 1)
        // The session's card: a click on it keeps that session's panel open.
        .keepsDetailPanelOpen()
        .accessibilityElement(children: .contain)
    }

    /// An ended session's card keeps its place, dimmed (SP52).
    static let endedOpacity = 0.6

    /// `fitting`: the name and the state stay at their full width (the side by side layout is chosen only when they fit); otherwise they
    /// truncate at the tail and the full name is in the help.
    private func header(fitting: Bool) -> some View {
        HStack(alignment: .center, spacing: Theme.Space.s3) {
            ToolLogo(tool: card.session.tool, size: Theme.LookSize.logo, brand: true).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                Text(verbatim: card.session.label).font(.scaled(.groupTitle, .title)).foregroundStyle(Theme.Look.ink)
                    .lineLimit(1).truncationMode(fitting ? .middle : .tail)
                    .padding(.horizontal, Theme.Space.s1)
                    .background(isOpen ? Theme.Look.pickRowLeading : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
                    .statsActivatable(cornerRadius: Theme.Radius.row, focusTint: Theme.Look.focus(material), action: open)
                    .help(card.session.label)
                    .accessibilityLabel(card.spoken).accessibilityHint("Opens the session")
                status
            }
            Spacer(minLength: Theme.Space.s2)
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                Text(verbatim: card.cpu).font(Theme.number(.figure)).foregroundStyle(card.cpuWarns ? Theme.Look.warning : Theme.Look.ink)
                // A floor's `+` hangs on the unit (SM1).
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(verbatim: "%")
                    Text(verbatim: card.cpuMark.trail)
                }
                .font(.scaled(.lead, .value)).foregroundStyle(Theme.Look.ink3)
            }
            .lineLimit(1).fixedSize()
        }
    }

    /// The warning icon and its words while the session is held over the line; a grey dot and plain words for a card its panel keeps.
    @ViewBuilder private var status: some View {
        HStack(spacing: Theme.Space.s2) {
            if card.cpuWarns {
                LookStateIcon(severity: .warning)
            } else {
                Circle().fill(Theme.Look.idle).frame(width: LookLegend.dot, height: LookLegend.dot)
            }
            Text(verbatim: card.status).foregroundStyle(Theme.Look.ink2)
        }
        .font(.scaled(.caption)).lineLimit(1)
        .padding(.horizontal, Theme.Space.s1)
    }

    private var tree: some View {
        VStack(spacing: 0) {
            HStack {
                Text(verbatim: card.session.tool.displayName)
                Spacer(minLength: 0)
                Text(verbatim: "CPU")
            }
            .font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).frame(height: Theme.Space.s5)
            ForEach(card.tree.indices, id: \.self) { index in
                let row = card.tree[index]
                HStack {
                    Text(verbatim: row.name).font(.scaled(.base, row.depth == 0 ? .value : .text))
                        .foregroundStyle(row.depth == 0 ? Theme.Look.ink : Theme.Look.ink2)
                        .padding(.leading, row.depth == 0 ? 0 : Theme.Space.s3).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: Theme.Space.s2)
                    Text(verbatim: row.cpu).font(.scaled(.base)).numerals().foregroundStyle(Theme.Look.ink2).lineLimit(1)
                }
                .frame(height: Theme.Space.s6)
                .overlay(alignment: .top) { Rectangle().fill(Theme.Look.hairline).frame(height: 1) }
            }
            if card.moreProcesses > 0 {
                Text(verbatim: "+\(card.moreProcesses) more").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
                    .frame(maxWidth: .infinity, minHeight: Theme.Space.s6, alignment: .leading)
                    .overlay(alignment: .top) { Rectangle().fill(Theme.Look.hairline).frame(height: 1) }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var footer: some View {
        HStack(spacing: Theme.Space.s2) {
            ForEach(card.ports, id: \.self) { PortChip(port: $0) }
            Spacer(minLength: 0)
            if card.phase != .ended {
                let canQuit = !AgentsEnd.eligible([card.session]).isEmpty
                LookButton(title: "Quit…", action: quit).disabled(!canQuit).accessibilityLabel("Quit \(card.session.label)")
                LookMenuButton(items: [LookMenuItem(title: "Force Quit…", enabled: canQuit, action: forceQuit)],
                               label: "More actions for \(card.session.label)", boxed: true)
            }
        }
    }
}
