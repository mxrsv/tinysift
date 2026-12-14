import Foundation

// The card dashboard Overview's logic (spec 2026-12-08-overview-dashboard D1 to D15, "Inferred, not decided", "Behavior and error cases").
// Logic only: no SwiftUI, no disk reads. Every figure is handed in from Smart Clean's own results, so the page never recomputes one.
//
// Public API
//   OverviewDashboardLayout                  the one-column threshold, the content cap and the column each card goes to
//   OverviewCleanCard.make(_:)               Smart Clean's lead card: figure, line and button for every state
//   OverviewCleanLists.make(...)             `Caches and tools` and `Your files`: rows, `N more`, no-access rows, the found and ticked parts
//   OverviewCleanLists.source(...)           what the lists read: this session's cards, or the last scan's kept cards after a relaunch (D17)
//   OverviewStartupDisk.make(...)            the Startup disk card's bar: used, what Clean frees now, free
//   OverviewAgentCard.make(...)              Agent sessions: at most three rows by folder, `N more`, a tool's limit on its first row

// MARK: Layout

enum OverviewDashboardLayout {
    /// Content narrower than this stacks every card in one column with Smart Clean first (half-screen tiling, the minimum window).
    static let oneColumnBelow: CGFloat = 600
    /// A card narrower than this drops its rows' size bars so names keep their room.
    static let dropsBarsBelow: CGFloat = 330

    static func isOneColumn(contentWidth: CGFloat) -> Bool { contentWidth < oneColumnBelow }

    /// The widest the padded content grows, or nil for the page's normal cap (`LookFrame.contentCap` plus the side margins). With the size
    /// policy on it is the width of a 1120 pt window beside the sidebar, so full screen and zoom keep the same card widths and centre
    /// them; with it off the window is landscape with no width cap, and the cards take the chart pages' width. `sidebarWidth` is the
    /// sidebar's width now.
    static func contentCap(sidebarWidth: CGFloat, policyOn: Bool = WindowPolicySwitch.isOn) -> CGFloat? {
        policyOn ? max(0, WindowLayout.policy.maximumWidth - sidebarWidth) : nil
    }

    /// The column (0 or 1) each card goes to, in order: each to the shorter column so far, the left one on a tie. `one` puts every card in
    /// column 0.
    static func columns(heights: [CGFloat], spacing: CGFloat, one: Bool) -> [Int] {
        guard !one else { return heights.map { _ in 0 } }
        var filled: [CGFloat] = [0, 0]
        return heights.map { height in
            let column = filled[0] <= filled[1] ? 0 : 1
            filled[column] += height + spacing
            return column
        }
    }

    /// The two lead cards' height in two columns; in one column a lead card takes what it needs, at least `leadMinimum`.
    static let leadHeight: CGFloat = 226
    static let leadMinimum: CGFloat = 190
    /// A list row's height (card rule 4) and the `N more` line's.
    static let rowHeight: CGFloat = 46
    static let moreHeight: CGFloat = 30
    /// An agent session's row (two lines), and the empty card's body.
    static let agentRowHeight: CGFloat = 52
    static let emptyHeight: CGFloat = 92
    /// The size bar of a list row and of a tool's limit; the scan's progress bar.
    static let sizeBarWidth: CGFloat = 56
    static let progressWidth: CGFloat = 320
}

// MARK: Smart Clean's lead card

/// What Smart Clean's card says and offers, from the same state Smart Clean and the sidebar read. The big figure is the round button's
/// (`CleanState.roundButtonFigure`, here `SmartCleanCards.Layout.sum`) with its `+` / `up to` mark, so the page, the sidebar, the menu bar and
/// the Dock say one number. Overview may start a scan (it reverses NL-F14) and opens Smart Clean for the rest.
struct OverviewCleanCard: Equatable {
    struct Figure: Equatable {
        let bytes: UInt64
        let mark: CleanSizeMark

        /// `12.9 GB`, `4.38 GB+`, `up to 3.2 GB`.
        var words: String { mark.write(CleanCopy.bytes(bytes)) }
    }

    enum Button: Equatable {
        /// Opens Smart Clean on the results.
        case clean
        case scan
        case scanAgain
        /// A scan or a clean runs: the button waits, with its words.
        case pending(String)

        var title: String {
            switch self {
            case .clean: "Review and clean"
            case .scan: "Scan"
            case .scanAgain: "Scan Again"
            case .pending(let words): words
            }
        }
    }

    /// The one big figure; nil while the card asks for a scan (`ask` stands in its place).
    let figure: Figure?
    /// The sentence that leads a card with no figure: never scanned, or a result too old to offer.
    let ask: String?
    /// The quiet line under the figure.
    let quiet: String
    /// The head's right side: how old the result is.
    let headNote: String?
    let button: Button
    /// A scan runs: the card shows the ask line, then the progress bar and the places line, which `LookOverviewCleanCard` draws from the
    /// scan's own state so the card's host does not redraw on every update. Never a figure: the card's figure does not drop when the scan ends.
    let isScanning: Bool

    struct Input {
        var mode: SmartCleanMode
        var cleaning = false
        /// The scan ended on an error that is not the user's stop (`CleanState.scanFailed`, never the shared `error`).
        var failed = false
        /// Smart Clean's words for a scan the user stopped.
        var stopped: String?
        /// `SmartCleanCards.Layout.sum`: the round button's figure for the current ticks.
        var sum = Figure(bytes: 0, mark: .exact)
        /// Every card's found bytes added up, and whether a card was found at all.
        var foundBytes: UInt64 = 0
        var hasCards = false
        var lastScan: CleanLastScan?
        var now = Date()
    }

    static let askLine = "See what you can clean"
    static let scanningLine = "Looking for things to clean"
    static let askQuiet = "Caches, packages, old downloads. Nothing moves until you clean."
    static let failedLine = "The scan did not finish."
    static let nothingLine = "Nothing to clean right now."

    static func make(_ input: Input) -> OverviewCleanCard {
        let fresh = input.lastScan.flatMap { $0.standing(at: input.now) == .stale ? nil : $0 }
        let age = input.lastScan?.age(at: input.now)

        if input.cleaning {
            return OverviewCleanCard(figure: input.sum, ask: nil, quiet: "Cleaning…", headNote: nil, button: .pending("Cleaning…"), isScanning: false)
        }
        if input.mode == .scanning {
            return OverviewCleanCard(figure: nil, ask: scanningLine, quiet: "", headNote: nil, button: .pending("Scanning…"), isScanning: true)
        }
        if input.mode == .results, !input.failed {
            let note = age.map { "Found \($0)" }
            if !input.hasCards || input.foundBytes == 0 {
                return OverviewCleanCard(figure: Figure(bytes: 0, mark: .exact), ask: nil, quiet: nothingLine, headNote: note, button: .scanAgain, isScanning: false)
            }
            let found = CleanCopy.bytes(input.foundBytes)
            let quiet = input.sum.bytes == 0 ? "nothing ticked, \(found) found" : "ready to clean, of \(found) found"
            return OverviewCleanCard(figure: input.sum, ask: nil, quiet: quiet, headNote: note, button: .clean, isScanning: false)
        }
        // Idle: never scanned, after a relaunch, stopped or failed. Only the last figure survives a relaunch (`CleanLastScan`).
        let lead: String = input.failed ? failedLine : input.stopped ?? ""
        if let fresh {
            let words = fresh.bytes == 0 ? nil : Figure(bytes: fresh.bytes, mark: fresh.mark)
            let quiet = !lead.isEmpty ? lead : words == nil ? nothingLine : "ready to clean at the last scan"
            return OverviewCleanCard(figure: words ?? Figure(bytes: 0, mark: .exact), ask: nil, quiet: quiet, headNote: age, button: .scanAgain, isScanning: false)
        }
        // Never scanned, or a result older than seven days: asked for as if never scanned.
        let quiet = lead.isEmpty ? askQuiet : lead
        return OverviewCleanCard(figure: nil, ask: askLine, quiet: quiet, headNote: nil, button: input.failed || input.stopped != nil ? .scanAgain : .scan,
                                 isScanning: false)
    }

    /// `5 of 13 places read`; before core reports a count, `Reading places`.
    static func placesLine(done: Int, total: Int) -> String { total > 0 ? "\(done) of \(total) places read" : "Reading places" }

    /// The share of places read, nil until core reports a count.
    static func progressShare(done: Int, total: Int) -> Double? { total > 0 ? min(1, Double(done) / Double(total)) : nil }

    /// The card's input as the host reads it from Smart Clean's state: the same `SmartCleanStatus` and `SmartCleanCards.Layout` the page and
    /// the round button read, so the figure is `CleanState.roundButtonFigure` for the current ticks.
    @MainActor static func input(from clean: CleanState, now: Date) -> Input {
        let status = SmartCleanStatus.of(clean)
        let layout = SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis)
        return Input(mode: status.mode, cleaning: clean.phase == .executing, failed: clean.scanFailed,
                     stopped: clean.scanCancelled ? clean.error?.message : nil,
                     sum: Figure(bytes: layout.sumBytes, mark: layout.sum.mark),
                     foundBytes: layout.cards.reduce(UInt64(0)) { $0.saturatingAdd($1.availableBytes) }, hasCards: !layout.cards.isEmpty,
                     lastScan: clean.lastScan, now: now)
    }
}

// MARK: The two lists

/// `Caches and tools` and `Your files` (D15): Smart Clean's categories, each found size with its ticked part in blue. Caches and tools
/// hold the cards of the Caches & Logs and Developer families; Your files holds Files & Trash, never ticked ahead. The route of a ticked
/// item depends on the preview and the Rebuilt setting, so the split is by family, never by route.
enum OverviewCleanLists {
    enum Kind: Equatable {
        case tools, files

        var title: String { self == .tools ? "Caches and tools" : "Your files" }
        /// Rows drawn before `N more` (the mock's counts).
        var rowLimit: Int { self == .tools ? 5 : 4 }

        init(family: CleanCatalog.Screen) { self = family == .filesTrash ? .files : .tools }
    }

    enum Phase: Equatable {
        case never, scanning, results

        init(_ mode: SmartCleanMode) {
            switch mode {
            case .idle: self = .never
            case .scanning: self = .scanning
            case .results: self = .results
            }
        }
    }

    /// One Smart Clean card as the lists read it.
    struct Entry: Equatable {
        let id: String
        let name: String
        let family: CleanCatalog.Screen
    }

    struct Row: Equatable, Identifiable {
        enum Figure: Equatable {
            /// Never scanned: the name alone.
            case none
            /// A scan runs and has not read this place.
            case reading
            /// macOS refused the read.
            case noAccess
            /// The card's found figure; `ticked` of its bytes are in the round button's figure.
            case found(CleanFigure, bytes: UInt64, ticked: UInt64)
        }

        let id: String
        let name: String
        let figure: Figure
    }

    struct More: Equatable {
        let count: Int
        /// What the folded rows hold; nil when no figure is known.
        let bytes: UInt64?
    }

    struct List: Equatable {
        let kind: Kind
        let rows: [Row]
        let more: More?
        /// The head's total: the found bytes of the list's cards; nil until a scan ends.
        let total: CleanFigure?
        /// A scan ended and found nothing in this list.
        let isEmpty: Bool

        var title: String { kind.title }
    }

    /// `catalogue` is every Smart Clean card in the catalogue's order (`CleanState.smartCards`); `cards` the cards with something found,
    /// largest first (`SmartCleanCards.Layout.cards`); `refused` the ids of the cards macOS refused to read (`Layout.refused`, by id).
    static func make(phase: Phase, catalogue: [Entry], cards: [SmartCleanCard], refused: Set<String>) -> (tools: List, files: List) {
        (list(.tools, phase: phase, catalogue: catalogue, cards: cards, refused: refused),
         list(.files, phase: phase, catalogue: catalogue, cards: cards, refused: refused))
    }

    /// What Overview and the widget board read from `CleanState`: this session's cards or, after a relaunch, the kept last scan while fresh.
    @MainActor static func source(clean: CleanState, now: Date) -> (phase: Phase, catalogue: [Entry], cards: [SmartCleanCard], refused: Set<String>) {
        let layout = SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis)
        let catalogue = clean.smartCards.map {
            Entry(id: $0.card.id, name: CleanCatalog.cardNames[$0.card.id] ?? $0.card.title, family: $0.family)
        }
        let refused = Set(catalogue.filter { layout.refused.contains($0.name) }.map(\.id))
        let resolved = source(mode: SmartCleanStatus.of(clean).mode, layout: layout, refused: refused, lastScan: clean.lastScan, catalogue: catalogue, now: now)
        return (resolved.phase, catalogue, resolved.cards, resolved.refused)
    }

    /// What the lists read (D17): this session's cards once it has scanned or while it scans; idle, the last scan's kept cards while they are
    /// fresh, drawn as results; else nothing found yet (never scanned, or older than `CleanLastScan.freshFor`). A kept card the catalogue no
    /// longer lists is dropped: it has no family.
    static func source(mode: SmartCleanMode, layout: SmartCleanCards.Layout, refused: Set<String>, lastScan: CleanLastScan?, catalogue: [Entry],
                       now: Date) -> (phase: Phase, cards: [SmartCleanCard], refused: Set<String>) {
        guard mode == .idle, let kept = lastScan?.freshCards(at: now) else { return (Phase(mode), layout.cards, refused) }
        let entries = Dictionary(catalogue.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let cards = kept.compactMap { saved in
            entries[saved.id].map { entry in
                let ticked = min(saved.ticked, saved.found)
                return SmartCleanCard(id: saved.id, name: entry.name, family: entry.family, categoryIDs: [],
                                      available: CleanFigure(bytes: saved.found, mark: saved.foundMark ?? .exact), availableBytes: saved.found,
                                      selected: CleanFigure(bytes: ticked), selectedBytes: ticked,
                                      mark: ticked == 0 ? .off : ticked >= saved.found ? .on : .mixed)
            }
        }
        return (.results, cards, [])
    }

    /// The largest found card's bytes across both lists: every row's bar is drawn on this one scale.
    static func scale(cards: [SmartCleanCard]) -> UInt64 { cards.map(\.availableBytes).max() ?? 0 }

    private static func list(_ kind: Kind, phase: Phase, catalogue: [Entry], cards: [SmartCleanCard], refused: Set<String>) -> List {
        let own = catalogue.filter { Kind(family: $0.family) == kind }
        guard phase == .results else {
            let figure: Row.Figure = phase == .scanning ? .reading : .none
            let rows = own.map { Row(id: $0.id, name: $0.name, figure: figure) }
            let shown = Array(rows.prefix(kind.rowLimit))
            let rest = rows.count - shown.count
            return List(kind: kind, rows: shown, more: rest > 0 ? More(count: rest, bytes: nil) : nil, total: nil, isEmpty: false)
        }
        let found = cards.filter { Kind(family: $0.family) == kind }
        let noAccess = own.filter { refused.contains($0.id) }.map { Row(id: $0.id, name: $0.name, figure: .noAccess) }
        // A no-access row always stays visible: the found rows give it room.
        let room = max(0, kind.rowLimit - noAccess.count)
        let rows = found.prefix(room).map { card in
            Row(id: card.id, name: card.name, figure: .found(card.available, bytes: card.availableBytes, ticked: min(card.selectedBytes, card.availableBytes)))
        } + noAccess
        let rest = found.dropFirst(room)
        let total = found.reduce(UInt64(0)) { $0.saturatingAdd($1.availableBytes) }
        let more = rest.isEmpty ? nil : More(count: rest.count, bytes: rest.reduce(UInt64(0)) { $0.saturatingAdd($1.availableBytes) })
        return List(kind: kind, rows: rows, more: more, total: CleanFigure(bytes: total, mark: mark(of: found)), isEmpty: found.isEmpty && noAccess.isEmpty)
    }

    /// A total is a floor when a card's figure is, a ceiling when one is.
    static func mark(of cards: [SmartCleanCard]) -> CleanSizeMark {
        CleanSizeMark.combined(cards.map(\.available.mark))
    }
}

// MARK: Startup disk

/// The Startup disk card (D2): the bar's parts are used (neutral), what a Clean frees now (blue) and free; the head's total is the free
/// space. A critical disk turns the bar's used part and the total red. What a Clean frees is `CleanRemoval.deletedBytes` for the current
/// ticks, never the round button's figure: a move to the Trash frees nothing until it is emptied.
struct OverviewStartupDisk: Equatable {
    let name: String?
    let totalBytes: UInt64
    let usedBytes: UInt64
    let freeBytes: UInt64
    /// What a Clean frees now, inside `usedBytes`; nil before a scan this session (the legend says `Not scanned`).
    let cleanFreesBytes: UInt64?
    let severity: Severity

    /// The used part left after Clean's, and Clean's, as shares of the whole disk: they add to `usedBytes`.
    var usedShare: Double { share(usedBytes - (cleanFreesBytes ?? 0)) }
    var cleanShare: Double { share(cleanFreesBytes ?? 0) }
    var freeShare: Double { share(freeBytes) }
    var isCritical: Bool { severity == .critical }

    private func share(_ bytes: UInt64) -> Double { totalBytes > 0 ? Double(bytes) / Double(totalBytes) : 0 }

    /// What a Clean frees for the current ticks (`CleanRemoval.deletedBytes`); nil while no scan result exists, so the legend says `Not scanned`.
    @MainActor static func cleanFrees(from clean: CleanState) -> UInt64? {
        SmartCleanStatus.of(clean).mode == .results
            ? SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis).selection.deletedBytes : nil
    }

    /// `capacity` as the disk reads it; `deletedBytes` is the current selection's `CleanRemoval.deletedBytes`, nil while no scan result exists.
    static func make(name: String?, totalBytes: UInt64, availableBytes: UInt64, deletedBytes: UInt64?) -> OverviewStartupDisk {
        let free = min(availableBytes, totalBytes)
        let used = totalBytes - free
        return OverviewStartupDisk(name: name, totalBytes: totalBytes, usedBytes: used, freeBytes: free,
                                   cleanFreesBytes: deletedBytes.map { min($0, used) }, severity: Severity.disk(usedBytes: used, totalBytes: totalBytes))
    }
}

// MARK: Agent sessions

/// Agent sessions (card rule 8): at most three rows named by folder, the tool, CPU, memory and port in the quiet line, `N more` beyond;
/// one sentence when none run. A tool's limit shows on its first row with the window name, its bar neutral (open question 1).
struct OverviewAgentCard: Equatable {
    struct Limit: Equatable {
        let percentLeft: Int
        let share: Double
        let window: String
        let severity: Severity
    }

    struct Session: Equatable {
        let id: String
        let tool: AgentTool
        /// The folder's name (`AgentSession.label`).
        let name: String
        let cpuPercent: Double?
        let memoryBytes: UInt64?
        let ports: [UInt16]
    }

    struct Row: Equatable, Identifiable {
        let id: String
        let tool: AgentTool
        let name: String
        let line: String
        let limit: Limit?
    }

    static let rowLimit = 3
    static let emptyLine = "No coding agents running"

    let rows: [Row]
    let more: Int
    /// The head's right side: `3 working`; nil with no session.
    let headTotal: String?

    /// `sessions` are every live session; `limits` the shortest-window read of each tool whose limit the app reads; `working` the count
    /// at work, nil while it is not known.
    static func make(sessions: [Session], limits: [AgentTool: Limit], working: Int?) -> OverviewAgentCard {
        let toolOrder = Dictionary(AgentTool.names.enumerated().map { ($1.tool, $0) }, uniquingKeysWith: { first, _ in first })
        // The busiest first; a session whose CPU is unread goes after the read ones, then by tool and folder so a redraw never swaps rows.
        let ranked = sessions.sorted { a, b in
            switch (a.cpuPercent, b.cpuPercent) {
            case let (x?, y?) where x != y: return x > y
            case (_?, nil): return true
            case (nil, _?): return false
            default: break
            }
            let (ta, tb) = (toolOrder[a.tool] ?? 0, toolOrder[b.tool] ?? 0)
            return ta != tb ? ta < tb : (a.name, a.id) < (b.name, b.id)
        }
        var shownTools: Set<AgentTool> = []
        let rows = ranked.prefix(rowLimit).map { session -> Row in
            let first = shownTools.insert(session.tool).inserted
            return Row(id: session.id, tool: session.tool, name: session.name, line: line(session), limit: first ? limits[session.tool] : nil)
        }
        let headTotal = sessions.isEmpty ? nil : working.map { "\($0) working" } ?? "\(sessions.count) \(sessions.count == 1 ? "session" : "sessions")"
        return OverviewAgentCard(rows: rows, more: max(0, ranked.count - rowLimit), headTotal: headTotal)
    }

    /// `Claude Code, 4.0% CPU, 1.9 GB, :3000`.
    static func line(_ session: Session) -> String {
        var parts = [session.tool.displayName]
        if let cpu = session.cpuPercent { parts.append("\(ResourceFormat.percent(cpu, digits: 1)) CPU") }
        if let memory = session.memoryBytes { parts.append(ResourceFormat.bytes(Double(memory))) }
        if !session.ports.isEmpty { parts.append(session.ports.sorted().map { ":\($0)" }.joined(separator: ", ")) }
        return parts.joined(separator: ", ")
    }

    /// The limit a tool's tile gives, as the Agents card reads it (`LookAgents.Row.Figure.left`); nil for any other state.
    static func limit(of figure: LookAgents.Row.Figure) -> Limit? {
        if case .left(let percent, let share, let window, let severity) = figure {
            return Limit(percentLeft: percent, share: share, window: window, severity: severity)
        }
        return nil
    }
}
