import SwiftUI

/// The right column while Review is closed (SC-U04): `What Smart Clean checks` on Idle,
/// `Currently checking` while scanning (SC-U21), `Clean by hand` (MN1) beside the table, each one card at the column's top; then
/// `Scan automatically` on every state, last (R1). Core's progress is read by the scanning
/// card alone, through `tracker`, so a tick redraws it, not the page.
struct SmartCleanRefreshRail: View {
    let state: SmartCleanRefreshState
    let tracker: () -> SmartCleanScanTracker
    var manual: [SmartCleanManualLine] = []
    /// Clean's kept result (`CleanState.lastScan`) and whether Clean scans now, for `Scan automatically`'s status block.
    var lastScan: CleanLastScan?
    var scanning = false
    let actions: SmartCleanActions

    static let checksTitle = "What Smart Clean checks"
    static let checkingTitle = "Currently checking"
    static let byHandTitle = "Clean by hand"

    var body: some View {
        VStack(spacing: LookFrame.gap) {
            stateCard
            ScanAutomaticallyCard(lastScan: lastScan, scanning: scanning)
        }
    }

    @ViewBuilder private var stateCard: some View {
        switch state {
        case .idle:
            SmartCleanRailCard(title: Self.checksTitle) {
                ForEach(CleanCatalog.Screen.allCases, id: \.self) { SmartCleanFamilyTile(family: $0) }
            }
        case .scanning:
            SmartCleanCheckingCard(tracker: tracker)
        case .results, .cleaning, .done:
            if !manual.isEmpty {
                SmartCleanRailCard(title: Self.byHandTitle) {
                    ForEach(manual) { SmartCleanByHandRow(line: $0, actions: actions) }
                }
            }
        }
    }
}

/// A right-column card: its title in `lead` bold, with a symbol before it where the card has one, then its rows (the mock's `.card`
/// with `h3`). Look v2's page (`LookSmartCleanPage`) also draws it `quiet` (no fill, a hairline edge: the mock's `.g.qt`, V25) and with a
/// `count` at the title's end (`Left to clean 2`); today's page passes neither.
struct SmartCleanRailCard<Rows: View>: View {
    let title: String
    var symbol: String?
    var quiet = false
    var count: String?
    @ViewBuilder var rows: Rows

    var body: some View {
        let content = VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.Space.s2) {
                if let symbol { Image(systemName: symbol).font(.icon(.small)).foregroundStyle(Theme.Look.ink2).accessibilityHidden(true) }
                Text(title).font(.scaled(.groupTitle, .title)).lineLimit(1).accessibilityAddTraits(.isHeader)
                if let count {
                    Spacer(minLength: 0)
                    Text(count).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).monospacedDigit().lineLimit(1)
                }
            }
            .frame(height: LookCardMetrics.titleLine).padding(.bottom, Theme.Space.s2)
            rows
        }
        .padding(.horizontal, Theme.Space.s4).padding(.vertical, Theme.Space.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        if quiet {
            content.overlay(RoundedRectangle(cornerRadius: Theme.Radius.group).strokeBorder(Theme.Look.hairline))
        } else {
            content.lookCard()
        }
    }
}

/// The three families' symbol and one line on this page (the mock's `What Smart Clean checks` and `Currently checking`).
extension CleanCatalog.Screen {
    var railSymbol: String {
        switch self {
        case .cachesLogs: "shippingbox"
        case .developer: "hammer"
        case .filesTrash: "trash"
        }
    }

    var railLine: String {
        switch self {
        case .cachesLogs: "App, browser and chat caches, logs"
        case .developer: "Packages, build files, Xcode"
        case .filesTrash: "Old downloads, screenshots, Trash"
        }
    }
}

/// Idle: one family, its symbol in a tile and its one line (SC-U04).
struct SmartCleanFamilyTile: View {
    let family: CleanCatalog.Screen

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            Image(systemName: family.railSymbol).font(.icon(.medium)).foregroundStyle(Theme.Look.ink2)
                .frame(width: Self.tile, height: Self.tile)
                .background(Theme.Look.quiet, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control).strokeBorder(Theme.Look.border))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(family.title).font(.scaled(.body, weight: .semibold))
                Text(family.railLine).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
            }
            .lineLimit(1)
        }
        .frame(height: Self.height)
        .accessibilityElement(children: .combine)
    }

    private static let tile: CGFloat = 30
    private static let height: CGFloat = 48
}

/// Scanning: `Currently checking`, one row per family (SC-U21). From Idle it rises in with the hero (SC-M01).
struct SmartCleanCheckingCard: View {
    let tracker: () -> SmartCleanScanTracker
    /// False until the entrance has started (on appearing).
    @State private var arrived = false
    @State private var width: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.playsEntryMotion) private var playsEntryMotion

    var body: some View {
        let moves = playsEntryMotion && !reduceMotion
        let scan = tracker()
        let narrow = (width ?? .infinity) < Self.narrowWidth
        SmartCleanRailCard(title: SmartCleanRefreshRail.checkingTitle) {
            ForEach(SmartCleanFamilyRow.rows(scan)) { SmartCleanFamilyRowView(row: $0, narrow: narrow) }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        // A scan with nothing checked was just started from Idle; mid-scan the card is simply there.
        .heroRising(moves && !arrived && scan.completed == 0, after: Self.delay, moves: moves, arrived: arrived)
        .onAppear { arrived = true }
    }

    /// The mock's `rail-in`: after the hero's title starts.
    private static let delay = 0.1
    /// SC-U80: below this width (a 1024 pt window) a family's size moves under its name, so the name keeps its width.
    private static let narrowWidth: CGFloat = 250
}

/// One family while scanning: Waiting (grey ring), Checking (the system spinner, the row in the picked fill, `<place>…`), part
/// checked (`n of m places`), Complete (green check; the row flashes green once, SC-M04); what it found at the right, or at the right of
/// its second line when the card is `narrow`.
private struct SmartCleanFamilyRowView: View {
    let row: SmartCleanFamilyRow
    var narrow = false
    @State private var flashing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.playsEntryMotion) private var playsEntryMotion

    var body: some View {
        let checking = if case .checking = row.state { true } else { false }
        HStack(spacing: Theme.Space.s3) {
            SmartCleanRefreshStatusMark(status: row.state.mark)
            Image(systemName: row.family.railSymbol).font(.icon(.medium)).foregroundStyle(Theme.Look.ink2)
                .frame(width: Theme.LookSize.logo).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(row.name).font(.scaled(.body, weight: .semibold))
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                    Text(row.line).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
                    if narrow {
                        Spacer(minLength: 0)
                        found(.caption)
                    }
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            if !narrow { found(.body) }
        }
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: Self.height)
        .background {
            let shape = RoundedRectangle(cornerRadius: Theme.Radius.row)
            if checking {
                shape.fill(LinearGradient(colors: [Theme.Look.pickRowLeading, Theme.Look.pickRowTrailing], startPoint: .leading, endPoint: .trailing))
            }
            shape.fill(Theme.Look.ok.opacity(flashing ? Self.flash : 0))
        }
        .onChange(of: row.state == .complete) { _, complete in
            guard complete, playsEntryMotion, !reduceMotion else { return }
            // The mock's `rowpop`: up to green at 30 % of 0.9 s, then gone.
            withAnimation(.easeOut(duration: Self.flashIn)) { flashing = true } completion: {
                withAnimation(.easeIn(duration: Self.flashOut)) { flashing = false }
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// What the family found: in the row's name type at its right, in its line's type on a narrow card.
    @ViewBuilder private func found(_ step: TypeScale.Step) -> some View {
        if let found = row.found {
            Text(found).font(.scaled(step, weight: .semibold)).numerals().lineLimit(1).fixedSize()
        }
    }

    /// The mock's `.frow`: 44 pt rows.
    private static let height: CGFloat = 44
    private static let flash = 0.12
    private static let flashIn = 0.27
    private static let flashOut = 0.63
}

/// Clean by hand (MN1) in the mock's layout: the item's name, then its size and its one action on a second line. The sentence why is
/// the action's tooltip and part of the spoken label. Copy command turns into Scan again once the command is on the pasteboard, as
/// on today's page (`SmartCleanManualSection`).
private struct SmartCleanByHandRow: View {
    let line: SmartCleanManualLine
    let actions: SmartCleanActions
    @State private var copied = false

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.s3) {
            Image(systemName: "iphone").font(.icon(.medium)).foregroundStyle(Theme.Look.ink2).frame(width: Theme.LookSize.logo)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                Text(line.name).font(.scaled(.body, weight: .semibold)).lineLimit(1)
                HStack(spacing: Theme.Space.s2) {
                    Text(line.size).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
                    Spacer(minLength: 0)
                    LookButton(title: copied ? SmartCleanManual.scanAgainTitle : line.actionTitle, action: act).fixedSize().help(line.sentence)
                }
            }
            .accessibilityElement(children: .contain).accessibilityLabel(line.spoken)
        }
        .padding(.vertical, Theme.Space.s2)
    }

    private func act() {
        if copied {
            copied = false
            actions.scan()
            return
        }
        switch line.action {
        case .getXcode: actions.open(SmartCleanManual.xcodeStoreURL)
        case .copyCommand(let command):
            actions.copy(command)
            copied = true
        }
    }
}
