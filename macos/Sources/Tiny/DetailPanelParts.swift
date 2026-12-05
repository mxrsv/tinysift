import AppKit
import SwiftUI

// The detail panels' shared parts: the lead block, a ruled line, the facts with their port chips, and a list of child processes.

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
