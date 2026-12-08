import Foundation
import TinyEngine

/// The card dashboard Overview's logic (spec 2026-12-08-overview-dashboard): the two Clean lists, Smart Clean's lead card in every state,
/// the Startup disk's parts, the agent rows and the one-column threshold.
@MainActor enum OverviewDashboardModelTests {
    private typealias Lists = OverviewCleanLists
    private typealias Card = OverviewCleanCard

    static func run() async throws {
        try oneColumnThresholdAndColumns()
        try listsSplitByFamilyAndOrder()
        try listsFoundVersusTickedAndMore()
        try noAccessRowsStayVisible()
        try listsBeforeAndDuringAScan()
        try cleanCardStates()
        try startupDisk()
        try agentRows()
        print("PASS: 8 Overview dashboard checks (600 pt one-column threshold and shorter-column placement, lists split by family and ordered by size, found versus ticked and `N more`, no-access rows kept, names without figures before a scan, Smart Clean card in six states, Startup disk parts with Clean frees = deletedBytes and critical, three agent rows plus `N more` with the limit on a tool's first row only)")
    }

    // MARK: Fixtures

    private static func card(_ id: String, _ family: CleanCatalog.Screen, found: UInt64, ticked: UInt64 = 0, mark: CleanSizeMark = .exact) -> SmartCleanCard {
        SmartCleanCard(id: id, name: id.uppercased(), family: family, categoryIDs: [id], available: CleanFigure(bytes: found, mark: mark),
                       availableBytes: found, selected: CleanFigure(bytes: ticked), selectedBytes: ticked, mark: ticked == 0 ? .off : ticked >= found ? .on : .mixed)
    }

    private static func entry(_ id: String, _ family: CleanCatalog.Screen) -> Lists.Entry { Lists.Entry(id: id, name: id.uppercased(), family: family) }

    // MARK: Layout

    private static func oneColumnThresholdAndColumns() throws {
        try check(OverviewDashboardLayout.isOneColumn(contentWidth: 599.9), "599.9 pt is one column")
        try check(!OverviewDashboardLayout.isOneColumn(contentWidth: 600), "600 pt is two columns")
        try check(OverviewDashboardLayout.contentCap(sidebarWidth: 212) == 908, "the content keeps the width of a 1120 pt window beside the sidebar")
        // Each card goes to the shorter column, the left one on a tie.
        let heights: [CGFloat] = [200, 100, 100, 100]
        try check(OverviewDashboardLayout.columns(heights: heights, spacing: 12, one: false) == [0, 1, 1, 0], "shorter column first: \(OverviewDashboardLayout.columns(heights: heights, spacing: 12, one: false))")
        try check(OverviewDashboardLayout.columns(heights: heights, spacing: 12, one: true) == [0, 0, 0, 0], "one column holds every card")
    }

    // MARK: Lists

    private static let catalogue = [entry("xc", .developer), entry("pkg", .developer), entry("user-caches", .cachesLogs), entry("logs", .cachesLogs),
                                    entry("models", .developer), entry("homebrew", .developer), entry("tools", .developer),
                                    entry("downloads", .filesTrash), entry("trash", .filesTrash), entry("shots", .filesTrash), entry("mail", .filesTrash),
                                    entry("transcripts", .filesTrash)]

    private static func listsSplitByFamilyAndOrder() throws {
        let cards = [card("xc", .developer, found: 9_000, ticked: 4_000), card("downloads", .filesTrash, found: 7_000), card("pkg", .developer, found: 3_000, ticked: 3_000),
                     card("trash", .filesTrash, found: 1_000), card("user-caches", .cachesLogs, found: 500, ticked: 500)]
        let (tools, files) = Lists.make(phase: .results, catalogue: catalogue, cards: cards, refused: [])
        try check(tools.rows.map(\.id) == ["xc", "pkg", "user-caches"], "Caches and tools: Developer and Caches & Logs cards, largest first: \(tools.rows.map(\.id))")
        try check(files.rows.map(\.id) == ["downloads", "trash"], "Your files: Files & Trash cards, largest first")
        try check(tools.title == "Caches and tools" && files.title == "Your files", "the two titles")
        try check(tools.total?.measure == CleanFigure(bytes: 12_500).measure, "the head total is the found bytes of the list's cards")
        try check(files.total?.measure == CleanFigure(bytes: 8_000).measure, "Your files' total")
        try check(Lists.scale(cards: cards) == 9_000, "one bar scale for both lists: the largest category")
    }

    private static func listsFoundVersusTickedAndMore() throws {
        let cards = (1...8).map { card("t\($0)", .developer, found: UInt64(10_000 - $0 * 1_000), ticked: $0 == 1 ? 4_000 : 0) }
        let (tools, _) = Lists.make(phase: .results, catalogue: cards.map { entry($0.id, .developer) }, cards: cards, refused: [])
        try check(tools.rows.count == 5, "five rows of Caches and tools: \(tools.rows.count)")
        guard case .found(let figure, let bytes, let ticked) = tools.rows[0].figure else {
            try check(false, "the first row has a figure")
            return
        }
        try check(bytes == 9_000 && ticked == 4_000 && figure.measure == CleanFigure(bytes: 9_000).measure, "a row shows the found bytes with its ticked part")
        try check(tools.more == Lists.More(count: 3, bytes: 9_000), "`3 more` holds the rest: \(String(describing: tools.more))")
        let few = Lists.make(phase: .results, catalogue: [], cards: [card("a", .filesTrash, found: 100)], refused: []).files
        try check(few.more == nil && few.rows.count == 1, "a short list has no `N more`")
        let empty = Lists.make(phase: .results, catalogue: catalogue, cards: [], refused: []).files
        try check(empty.isEmpty && empty.rows.isEmpty, "a scan that found nothing in a list says so")
    }

    private static func noAccessRowsStayVisible() throws {
        let cards = (1...6).map { card("f\($0)", .filesTrash, found: UInt64(9_000 - $0 * 100)) }
        let cat = cards.map { entry($0.id, .filesTrash) } + [entry("mail", .filesTrash)]
        let files = Lists.make(phase: .results, catalogue: cat, cards: cards, refused: ["mail"]).files
        try check(files.rows.count == 4 && files.rows.last?.id == "mail" && files.rows.last?.figure == .noAccess, "the no-access row stays visible, last: \(files.rows.map(\.id))")
        try check(files.rows.dropLast().allSatisfy { if case .found = $0.figure { true } else { false } } && files.more?.count == 3, "the found rows give it room: \(String(describing: files.more))")
        try check(!files.isEmpty, "a list with only a no-access row is not empty")
    }

    private static func listsBeforeAndDuringAScan() throws {
        let never = Lists.make(phase: .never, catalogue: catalogue, cards: [], refused: [])
        try check(never.tools.rows.count == 5 && never.tools.rows.allSatisfy { $0.figure == .none }, "never scanned: names without figures")
        try check(never.tools.rows.first?.id == "xc" && never.tools.more?.count == 2 && never.tools.more?.bytes == nil, "never scanned: catalogue order, `2 more` with no figure")
        try check(never.tools.total == nil && never.files.total == nil, "no total before a scan")
        let scanning = Lists.make(phase: .scanning, catalogue: catalogue, cards: [], refused: [])
        try check(scanning.files.rows.count == 4 && scanning.files.rows.allSatisfy { $0.figure == .reading }, "scanning: placeholders in every row")
    }

    // MARK: Smart Clean's card

    private static func figure(_ bytes: UInt64, _ mark: CleanSizeMark = .exact) -> Card.Figure { Card.Figure(bytes: bytes, mark: mark) }

    private static func cleanCardStates() throws {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let fresh = CleanLastScan(bytes: 12_900_000_000, isLowerBound: false, finishedAt: now.addingTimeInterval(-3 * 3_600))
        let old = CleanLastScan(bytes: 12_900_000_000, isLowerBound: false, finishedAt: now.addingTimeInterval(-8 * 86_400))

        var input = Card.Input(mode: .idle, now: now)
        var made = Card.make(input)
        try check(made.figure == nil && made.ask == Card.askLine && made.button == .scan, "never scanned: the ask and Scan")

        input.lastScan = old
        made = Card.make(input)
        try check(made.figure == nil && made.button == .scan, "older than 7 days: asked for as if never scanned")

        input.lastScan = fresh
        made = Card.make(input)
        try check(made.figure == figure(12_900_000_000) && made.button == .scanAgain && made.headNote == "3 hours ago",
                  "after a relaunch: the last figure with its age and Scan Again: \(made)")

        input.lastScan = CleanLastScan(bytes: 4_000_000_000, isLowerBound: true, finishedAt: now.addingTimeInterval(-60))
        try check(Card.make(input).figure == figure(4_000_000_000, .atLeast), "the last figure keeps its `+` mark")

        input.failed = true
        made = Card.make(input)
        try check(made.quiet == Card.failedLine && made.button == .scanAgain, "scan failed: did not finish, Scan Again")
        input.failed = false

        input = Card.Input(mode: .scanning, scanFoundBytes: 2_300_000_000, placesDone: 5, placesTotal: 13, lastScan: fresh, now: now)
        made = Card.make(input)
        try check(made.isScanning && made.figure == figure(2_300_000_000) && made.button == .pending("Scanning…") && made.progress == 5.0 / 13.0,
                  "scanning: the figure counts what was found so far, the button waits")

        input.scanFoundBytes = nil
        made = Card.make(input)
        try check(made.figure == nil && made.ask == Card.scanningLine, "scanning before anything is found: no `0 bytes`")

        input = Card.Input(mode: .results, sum: figure(12_900_000_000, .upTo), foundBytes: 37_300_000_000, hasCards: true, lastScan: fresh, now: now)
        made = Card.make(input)
        try check(made.figure == figure(12_900_000_000, .upTo) && made.figure?.words == "up to \(CleanCopy.bytes(12_900_000_000))",
                  "results: the round button's figure with its mark")
        try check(made.button == .clean && made.quiet == "ready to clean, of \(CleanCopy.bytes(37_300_000_000)) found", "results: Clean and the found total: \(made.quiet)")

        input.sum = figure(0)
        try check(Card.make(input).quiet == "nothing ticked, \(CleanCopy.bytes(37_300_000_000)) found", "found but nothing ticked")
        input.hasCards = false
        input.foundBytes = 0
        made = Card.make(input)
        try check(made.quiet == Card.nothingLine && made.button == .scanAgain, "a scan that found nothing")

        input = Card.Input(mode: .results, cleaning: true, sum: figure(100), hasCards: true, now: now)
        try check(Card.make(input).button == .pending("Cleaning…"), "while cleaning the button waits")
    }

    // MARK: Startup disk

    private static func startupDisk() throws {
        let gb: UInt64 = 1_000_000_000
        let disk = OverviewStartupDisk.make(name: "Macintosh HD", totalBytes: 500 * gb, availableBytes: 250 * gb, deletedBytes: 10 * gb)
        try check(disk.usedBytes == 250 * gb && disk.freeBytes == 250 * gb && disk.cleanFreesBytes == 10 * gb, "used, free and what Clean deletes now")
        try check(abs(disk.usedShare - 0.48) < 1e-9 && abs(disk.cleanShare - 0.02) < 1e-9 && abs(disk.freeShare - 0.5) < 1e-9, "the three parts add to the disk")
        try check(abs(disk.usedShare + disk.cleanShare + disk.freeShare - 1) < 1e-9, "the shares sum to one")
        try check(disk.severity == .normal && !disk.isCritical, "a half-full disk is normal")
        let notScanned = OverviewStartupDisk.make(name: nil, totalBytes: 500 * gb, availableBytes: 250 * gb, deletedBytes: nil)
        try check(notScanned.cleanFreesBytes == nil && notScanned.cleanShare == 0, "no scan: Clean frees nothing yet")
        let tooMuch = OverviewStartupDisk.make(name: nil, totalBytes: 100 * gb, availableBytes: 90 * gb, deletedBytes: 50 * gb)
        try check(tooMuch.cleanFreesBytes == 10 * gb, "Clean frees at most what is used")
        let critical = OverviewStartupDisk.make(name: nil, totalBytes: 500 * gb, availableBytes: 2 * gb, deletedBytes: 1 * gb)
        try check(critical.isCritical, "a nearly full disk is critical: bar and total turn red")
    }

    // MARK: Agents

    private static func session(_ id: String, _ tool: AgentTool, cpu: Double?, memory: UInt64? = 500_000_000, ports: [UInt16] = []) -> OverviewAgentCard.Session {
        OverviewAgentCard.Session(id: id, tool: tool, name: id, cpuPercent: cpu, memoryBytes: memory, ports: ports)
    }

    private static func agentRows() throws {
        let left = OverviewAgentCard.Limit(percentLeft: 50, share: 0.5, window: "5-hour", severity: .normal)
        let card = OverviewAgentCard.make(sessions: [session("a", .claudeCode, cpu: 4, ports: [3000]), session("b", .claudeCode, cpu: 9), session("c", .codex, cpu: 1),
                                                     session("d", .antigravity, cpu: 0.5), session("e", .openCode, cpu: nil)],
                                          limits: [.claudeCode: left, .codex: left], working: 3)
        try check(card.rows.map(\.id) == ["b", "a", "c"] && card.more == 2, "three rows by CPU and `2 more`: \(card.rows.map(\.id)), \(card.more)")
        try check(card.rows[0].limit == left && card.rows[1].limit == nil && card.rows[2].limit == left, "a tool's limit shows on its first row only")
        try check(card.headTotal == "3 working", "the head counts what works")
        try check(card.rows[1].line == "Claude Code, \(ResourceFormat.percent(4, digits: 1)) CPU, \(ResourceFormat.bytes(500_000_000)), :3000", "the quiet line: \(card.rows[1].line)")
        let one = OverviewAgentCard.make(sessions: [session("x", .codex, cpu: 1)], limits: [:], working: nil)
        try check(one.rows.count == 1 && one.more == 0 && one.headTotal == "1 session", "one session, no `N more`")
        let none = OverviewAgentCard.make(sessions: [], limits: [:], working: 0)
        try check(none.rows.isEmpty && none.headTotal == nil && OverviewAgentCard.emptyLine.contains("No coding agents"), "none running: no rows, one sentence")
    }
}
