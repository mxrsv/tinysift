import AppKit
import SwiftUI

/// The one detail popover every app, process and session opens on CPU, RAM and Agents, and what Search lands on (PO1, SP38,
/// SP39): about 384 pt wide, a header (mark, name, kind), the content its object and page decide, and an action bar at the foot
/// with one button and a `…` menu. A page puts it in `detailPopover`, which anchors it beside the row with the system popover's
/// arrow, and closes it on Esc or a click outside; past `PopoverCard.maxHeight` the content scrolls and the bar stays in view.
struct DetailPopoverFrame<Mark: View, Content: View>: View {
    let title: String
    let kind: String
    let actions: DetailPopoverActions
    /// The bound process has ended or its PID was reused: the popover says so and offers nothing (PO1).
    var ended = false
    let perform: (PopoverAction) -> Void
    @ViewBuilder var mark: Mark
    @ViewBuilder var content: Content

    static var width: CGFloat { 384 }
    static var endedNote: String { "This process has ended." }

    var body: some View {
        PopoverCard(width: Self.width) {
            VStack(alignment: .leading, spacing: Theme.Space.s3) {
                header
                content
            }
            .padding(.horizontal, 6).padding(.top, Theme.Space.s1)
        } footer: {
            actionBar.padding(.horizontal, 6)
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            mark.frame(width: 34, height: 34)
                .background(Theme.Soft.quiet, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.Hairline.border))
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: title).font(.scaled(.lead)).lineLimit(1).truncationMode(.tail)
                Text(verbatim: kind).font(.scaled(.caption)).foregroundStyle(Theme.textMuted).lineLimit(1).truncationMode(.middle)
            }
        }
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }

    private var actionBar: some View {
        HStack(spacing: Theme.Space.s2) {
            if ended { Text(verbatim: Self.endedNote).font(.scaled(.caption)).foregroundStyle(Theme.textMuted) }
            Spacer(minLength: 0)
            if let primary = actions.primary {
                Button(primary.title) { perform(primary) }.buttonStyle(PillButtonStyle())
                    .accessibilityLabel("\(primary.title) \(title)")
            }
            if !actions.menu.isEmpty {
                Menu {
                    ForEach(actions.menu, id: \.self) { action in
                        Button(action.title, role: action.isDestructive ? .destructive : nil) { perform(action) }
                    }
                } label: { MoreMenuLabel() }
                    .moreMenuStyle()
                    .accessibilityLabel("More actions for \(title)")
            }
        }
    }
}

/// The lead block: the page's measure as the largest figure with its unit, and two labelled figures on the right.
struct PopoverLeadView: View {
    let figure: String
    let unit: String
    let stats: [PopoverStat]

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: 18) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(verbatim: figure).font(.scaled(.total, .title)).numerals().tracking(-0.68)
                Text(verbatim: unit).font(.scaled(.lead, weight: .semibold)).foregroundStyle(Theme.Look.ink2)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            ForEach(stats.indices, id: \.self) { index in
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: stats[index].label).font(.scaled(.caption)).foregroundStyle(Theme.textMuted)
                    Text(verbatim: stats[index].value).font(.scaled(.lead, .title)).numerals()
                }
                .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// One line between two rules: the other measure (`Memory`, `CPU`) or the limit a session spends (`Spends`).
struct PopoverRuledLine: View {
    let label: String
    let value: String
    var valueColor: Color = Theme.text

    var body: some View {
        HStack {
            Text(verbatim: label).foregroundStyle(Theme.Look.ink2)
            Spacer(minLength: Theme.Space.s3)
            Text(verbatim: value).fontWeight(.semibold).numerals().foregroundStyle(valueColor).lineLimit(1)
        }
        .font(.scaled(.body))
        .padding(.vertical, Theme.Space.s2)
        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
        .accessibilityElement(children: .combine)
    }
}

/// The facts: PID, Parent, Path or Folder, and ports as chips that open `http://localhost:<port>`.
struct PopoverFacts: View {
    let items: [PopoverFactItem]

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 5) {
            ForEach(items.indices, id: \.self) { index in
                GridRow {
                    Text(verbatim: items[index].label).foregroundStyle(Theme.textMuted).frame(width: 72, alignment: .leading)
                    value(items[index].value)
                }
            }
        }
        .font(.scaled(.caption))
    }

    @ViewBuilder private func value(_ value: PopoverFactItem.Value) -> some View {
        switch value {
        case .text(let text):
            Text(verbatim: text).monospacedDigit().lineLimit(1).truncationMode(.tail)
        case .path(let path):
            Text(verbatim: path).font(.scaled(.caption, design: .monospaced)).lineLimit(1).truncationMode(.middle).help(path)
        case .ports(let ports):
            HStack(spacing: 6) {
                ForEach(ports, id: \.self) { port in PortChip(port: port) }
            }
        }
    }
}

/// A listening port as a chip that opens it in the browser (PO3).
struct PortChip: View {
    let port: UInt16

    @ViewBuilder var body: some View {
        LookChip(text: ":\(port) ↗", mono: true)
            .statsActivatable(cornerRadius: Theme.Radius.row, focusTint: Theme.Look.hover) { openInBrowser() }
            .accessibilityLabel("Open port \(port) in the browser")
    }

    private func openInBrowser() {
        if let url = URL(string: "http://localhost:\(port)") { NSWorkspace.shared.open(url) }
    }
}

/// The popover's list: an app's child processes, with `+N more`.
struct PopoverList: View {
    let items: [PopoverListItem]
    var more = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(items.indices, id: \.self) { index in
                HStack {
                    Text(verbatim: items[index].name).lineLimit(1).truncationMode(.tail).padding(.leading, CGFloat(items[index].depth) * 12)
                    Spacer(minLength: Theme.Space.s2)
                    Text(verbatim: items[index].value).numerals().foregroundStyle(Theme.Look.ink2).lineLimit(1)
                }
                .padding(.vertical, 3)
                .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
                .accessibilityElement(children: .combine)
            }
            if more > 0 { Text(verbatim: "+\(more) more").foregroundStyle(Theme.textMuted).padding(.vertical, 3) }
        }
        .font(.scaled(.caption))
    }
}
