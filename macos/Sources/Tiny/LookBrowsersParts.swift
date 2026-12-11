import AppKit
import SwiftUI

// The blocks of a profile's panel (`LookBrowsersPanel`): one card per part with its tick, the part's figure, bar and lines, the Full Disk
// Access line where macOS refused a read, and Safari's history line (B18, B23).
//
// Public API
//   LookBrowserPart, LookBrowserFigure, LookBrowserBar, LookBrowserLine, LookBrowserAccessLine, LookBrowserSafariHistory

/// One part as a card (mock `.g.part`): the tick (the table rows' pick circle), the part's System Settings tile and name, then what the
/// part holds.
struct LookBrowserPart<Content: View>: View {
    let title: String
    /// The `.fill` symbol drawn white on the part's tile (DESIGN.md "macOS category icons are System Settings tiles").
    let symbol: String
    /// The part's own tile tone (`Theme.Look.browser…Tile`).
    let tone: Color
    let tick: Binding<Bool>?
    /// A figure at the head's end (the Browsers panel's Space total).
    var trailing: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            HStack(spacing: Theme.Space.s2) {
                if let tick {
                    Toggle(isOn: tick) { Text(title) }.toggleStyle(LookTickToggleStyle(pickCircle: true))
                        .help(tick.wrappedValue ? "Leave out" : "Include")
                }
                LookCategoryTile(symbol: symbol, tone: tone)
                Text(title).font(.scaled(.base, .value)).foregroundStyle(Theme.Look.ink).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if let trailing { Text(trailing).font(.scaled(.base, .value)).foregroundStyle(Theme.Look.ink2).numerals().lineLimit(1).fixedSize() }
            }
            .frame(minHeight: Theme.LookSize.smallControl)
            content
        }
        .padding(Theme.Space.card)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lookCard()
    }
}

/// The part's figure with a smaller unit, and its quiet line (mock `.part .v`).
struct LookBrowserFigure: View {
    let number: String
    let unit: String
    let note: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                Text(number).font(Theme.number(.total)).foregroundStyle(Theme.Look.ink)
                if !unit.isEmpty { Text(unit).font(.scaled(.lead)).foregroundStyle(Theme.Look.ink3) }
            }
            .fixedSize()
            .accessibilityElement(children: .combine)
            Text(note).font(.scaled(.second)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.tail).help(note)
        }
        .padding(.top, Theme.Space.s1)
    }
}

/// The part's stepped bar and its legend, one set (mock `.pbar`, `.lg`). `always` keeps a legend item that reads 0 (Privacy's three).
struct LookBrowserBar: View {
    let steps: LookSteps
    let format: (Double) -> String
    var always: [String] = []
    @State private var lit: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            LookSteppedBar(steps: steps, format: format, lit: $lit)
            LookLegend(items: items, packed: true, summary: true, lit: $lit)
        }
        .padding(.top, Theme.Space.s2)
    }

    private var items: [LookLegend.Item] {
        let shown = LookSteppedBar.legend(steps, format: format)
        guard !always.isEmpty else { return shown }
        let rest = steps.rest.map { [LookLegend.Item(name: $0.name, value: format($0.value), color: $0.tone)] } ?? []
        let drawn = shown + rest
        return always.map { name in
            drawn.first { $0.name == name } ?? LookLegend.Item(name: name, value: format(0), color: Theme.Look.track)
        }
    }
}

/// A line inside a part (mock `.hr`): a symbol, a sentence, then a figure and a quiet note at the end.
struct LookBrowserLine: View {
    let symbol: String
    var tint: Color = Theme.Look.ink2
    let text: String
    var value: String?
    var note: String?

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            Image(systemName: symbol).font(.icon(.small, .value)).foregroundStyle(tint).frame(width: Theme.LookSize.logo)
                .accessibilityHidden(true)
            Text(text).font(.scaled(.base)).foregroundStyle(Theme.Look.ink).lineLimit(1).truncationMode(.tail).help(text)
            Spacer(minLength: Theme.Space.s2)
            if let value { Text(value).font(.scaled(.base, .value)).foregroundStyle(Theme.Look.ink).numerals().lineLimit(1).fixedSize() }
            if let note { Text(note).font(.scaled(.second)).foregroundStyle(Theme.Look.ink3).lineLimit(1).fixedSize() }
        }
        .frame(minHeight: Theme.LookSize.cardButton)
        .accessibilityElement(children: .combine)
    }
}

/// The Full Disk Access line (mock `notReady` locked): the lock, what macOS withholds and the button that opens the app's guide.
struct LookBrowserAccessLine: View {
    let open: () -> Void

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            Image(systemName: "lock").font(.icon(.medium, .value)).foregroundStyle(Theme.Look.warning).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(BrowsersCopy.accessTitle).font(.scaled(.base)).foregroundStyle(Theme.Look.ink)
                Text(BrowsersCopy.accessDetail).font(.scaled(.second)).foregroundStyle(Theme.Look.ink3)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            LookButton(title: BrowsersCopy.accessAction, height: Theme.LookSize.smallControl, action: open).fixedSize()
        }
        .padding(.horizontal, Theme.Space.card).padding(.vertical, Theme.Space.s2)
        .lookCard()
        .accessibilityElement(children: .contain)
    }
}

/// Safari's history is never edited (B18): the line points to Safari's own Clear History.
struct LookBrowserSafariHistory: View {
    let bundleID: String

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            LookBrowserLine(symbol: "clock", text: BrowsersCopy.safariHistory)
            LookButton(title: "Open Safari", height: Theme.LookSize.smallControl, bare: true) {
                if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                    NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
                }
            }
            .fixedSize()
        }
    }
}
