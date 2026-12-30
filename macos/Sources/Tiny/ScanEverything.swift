import Foundation
import Observation

// One scan of every tool that finds space, and one total (spec 2026-12-13-widget-board, D285 to D288). Logic only: `AppStateEverything` ties it
// to the tools and `BoardEverythingSheetView` draws it. It reads and scans; nothing here cleans, ticks or moves anything.
//
// Public API
//   ScanEverythingTool     the five tools, in the order they run
//   ScanEverythingState    runs their scans one after the other, with Stop
//   ScanEverythingTotals   what they found, a path two of them list counted once
//   BoardEverythingSheet   every word the sheet shows

/// The tools one press scans, in the order they run and in the order a shared path is counted: the first one that lists it keeps it.
enum ScanEverythingTool: String, CaseIterable, Identifiable, Sendable {
    case smartClean, projects, largeFiles, duplicates, browsers

    var id: String { rawValue }

    var title: String {
        switch self {
        case .smartClean: "Smart Clean"
        case .projects: "Projects"
        case .largeFiles: "Large Files"
        case .duplicates: "Duplicates"
        case .browsers: "Browsers"
        }
    }

    /// Its scan, as the rest of the app names it.
    var scan: RunningScan {
        switch self {
        case .smartClean: .clean
        case .projects: .projects
        case .largeFiles: .largeFiles
        case .duplicates: .duplicates
        case .browsers: .browsers
        }
    }

    /// What it looks for, under its name while the scan runs.
    var looksFor: String {
        switch self {
        case .smartClean: "Caches, logs, downloaded packages"
        case .projects: "Build folders and node_modules"
        case .largeFiles: "Big files in your home folder"
        case .duplicates: "Files with identical contents"
        case .browsers: "Browser caches and offline data"
        }
    }
}

/// Runs the tools' own scans one after the other (D285): each keeps its list, its figure and its sheet, as if its own button was pressed.
@MainActor @Observable
final class ScanEverythingState {
    /// Where one tool stands in this run.
    enum Step: Equatable {
        case waiting, running, done
        /// Its scan failed or was stopped.
        case unfinished
        /// Its scan could not start: something else holds it.
        case held
    }

    enum Phase: Equatable { case idle, running, ended }

    /// One tool's scan. `start` is nil when the tool refuses; `finished` says whether the scan that just ended has a result.
    struct Source {
        let isScanning: @MainActor () -> Bool
        let start: @MainActor () -> Task<Void, Never>?
        let cancel: @MainActor () -> Void
        let finished: @MainActor () -> Bool
        /// The scan running now looks at all this tool covers. One of a single row (the Trash's, before Empty Trash) is not the tool's result.
        var scansAll: @MainActor () -> Bool = { true }
    }

    private(set) var phase: Phase = .idle
    private(set) var steps: [ScanEverythingTool: Step] = [:]
    /// What each held tool had to wait for when its turn came, by name.
    private(set) var waitedFor: [ScanEverythingTool: String] = [:]
    private(set) var startedAt: Date?
    private(set) var finishedAt: Date?
    /// Stop was pressed: the running tool is ending and no other starts.
    private(set) var stopping = false
    /// The scan this run started itself. One the person started before from the tool's own sheet is waited for, never stopped from here.
    @ObservationIgnored private var own: ScanEverythingTool?
    /// The write that holds a tool's scan up now, by name; nil when nothing does.
    @ObservationIgnored private var heldBy: @MainActor (ScanEverythingTool) -> String? = { _ in nil }
    @ObservationIgnored private var sources: [ScanEverythingTool: Source] = [:]
    @ObservationIgnored private let now: () -> Date
    /// How often a scan someone else started is looked at.
    @ObservationIgnored private let pace: Duration

    init(now: @escaping () -> Date = Date.init, pace: Duration = .milliseconds(200)) {
        self.now = now
        self.pace = pace
    }

    var doneCount: Int { steps.values.filter { $0 == .done }.count }
    /// Tools that will not run any more in this pass, whatever came of them.
    var endedCount: Int { steps.values.filter { $0 != .waiting && $0 != .running }.count }

    @discardableResult
    func start(_ sources: [ScanEverythingTool: Source], heldBy: @escaping @MainActor (ScanEverythingTool) -> String? = { _ in nil }) -> Task<Void, Never>? {
        guard phase != .running else { return nil }
        self.sources = sources
        self.heldBy = heldBy
        phase = .running
        stopping = false
        startedAt = now()
        finishedAt = nil
        waitedFor = [:]
        steps = Dictionary(uniqueKeysWithValues: ScanEverythingTool.allCases.map { ($0, Step.waiting) })
        return Task {
            for tool in ScanEverythingTool.allCases {
                let step = await run(tool)
                steps[tool] = step
            }
            own = nil
            stopping = false
            finishedAt = now()
            phase = .ended
        }
    }

    private func run(_ tool: ScanEverythingTool) async -> Step {
        guard !stopping, let source = sources[tool] else { return .unfinished }
        steps[tool] = .running
        if source.isScanning() {
            // The tool's own button was pressed first: that scan is this one's too, unless it looks at a part only. Then this run's follows it.
            let whole = source.scansAll()
            while source.isScanning(), !stopping { try? await Task.sleep(for: pace) }
            if stopping || whole { return whole && !source.isScanning() && source.finished() ? .done : .unfinished }
        }
        guard let scan = source.start() else {
            waitedFor[tool] = heldBy(tool)
            return .held
        }
        own = tool
        await scan.value
        own = nil
        return source.finished() ? .done : .unfinished
    }

    /// Stop: the running tool's scan ends as its own Stop ends it, and the rest do not start. What the finished tools found stays.
    func stop() {
        guard phase == .running, !stopping else { return }
        stopping = true
        // Only a scan still running: a tool's Cancel also ends whatever else its state runs, a Clean confirmed meanwhile included.
        if let own, let source = sources[own], source.isScanning() { source.cancel() }
    }

    #if TINY_SNAPSHOTS
    /// A scene's standing, with no scan run.
    func showForScene(_ phase: Phase, steps: [ScanEverythingTool: Step], finishedAt: Date?) {
        self.phase = phase
        self.steps = steps
        self.finishedAt = finishedAt
    }
    #endif
}

/// What one tool found, as its own sheet counts it.
struct ScanEverythingFound: Equatable {
    /// One thing the figure counts, where core named its path.
    struct Item: Equatable {
        let path: String
        let bytes: UInt64
    }

    let tool: ScanEverythingTool
    let bytes: UInt64
    var mark: CleanSizeMark = .exact
    /// Smart Clean's ticked part: what its Clean takes as it stands. Zero for every other tool, which ticks nothing here.
    var ticked: UInt64 = 0
    var tickedMark: CleanSizeMark = .exact
    var items: [Item] = []
    /// Some of its folders or files could not be read, so it may hold more.
    var unread = false
    /// An open app's caches were passed over (#360) and are in no figure or its mark: said, as on Smart Clean's own sheet. Those its figure
    /// counts (`FoundMore.heldBytes`) are not among them.
    var skipsOpenApps = false
}

/// The five figures as one (D286). A path two tools list counts once, in the first of them (`ScanEverythingTool`'s order); a folder that holds
/// something already counted counts without it.
struct ScanEverythingTotals: Equatable {
    /// Bytes two tools both list.
    struct Shared: Equatable {
        let first: ScanEverythingTool
        let second: ScanEverythingTool
        let bytes: UInt64
    }

    let found: [ScanEverythingFound]
    let total: UInt64
    let mark: CleanSizeMark
    /// What Smart Clean has ticked.
    let ticked: UInt64
    let tickedMark: CleanSizeMark
    /// The rest: the total without the ticked part, so the two always add up.
    var toCheck: UInt64 { total - ticked }
    let shared: [Shared]
    /// A tool could not read everything it looked at: the total is a floor.
    let unread: Bool

    var sharedBytes: UInt64 { shared.reduce(UInt64(0)) { $0.saturatingAdd($1.bytes) } }

    init(_ parts: [ScanEverythingFound]) {
        let order = ScanEverythingTool.allCases
        found = order.compactMap { tool in parts.first { $0.tool == tool } }
        var counted = Counted()
        var sum: UInt64 = 0
        var shared: [Shared] = []
        for part in found {
            var twice: [ScanEverythingTool: UInt64] = [:]
            for item in part.items {
                for (tool, bytes) in counted.overlap(of: item) { twice[tool, default: 0] = twice[tool, default: 0].saturatingAdd(bytes) }
            }
            // The tool's own figure is what its sheet says; never take off more than it holds.
            var left = part.bytes
            for tool in order {
                guard let bytes = twice[tool], bytes > 0 else { continue }
                let off = min(bytes, left)
                left -= off
                if off > 0 { shared.append(Shared(first: tool, second: part.tool, bytes: off)) }
            }
            sum = sum.saturatingAdd(left)
            counted.add(part.items, of: part.tool)
        }
        ticked = found.reduce(UInt64(0)) { $0.saturatingAdd(min($1.ticked, $1.bytes)) }
        tickedMark = CleanSizeMark.combined(found.filter { $0.ticked > 0 }.map(\.tickedMark))
        total = max(sum, ticked)
        unread = found.contains(where: \.unread)
        mark = CleanSizeMark.combined(found.filter { $0.bytes > 0 || $0.mark == .atLeast }.map(\.mark) + [CleanSizeMark.floor(unread)])
        self.shared = shared
    }

    /// The paths counted so far. Every counted item adds its bytes to each folder above it, so a folder's overlap is one lookup.
    private struct Counted {
        private var owner: [String: ScanEverythingTool] = [:]
        private var below: [String: [ScanEverythingTool: UInt64]] = [:]

        func overlap(of item: ScanEverythingFound.Item) -> [ScanEverythingTool: UInt64] {
            let path = Self.clean(item.path)
            if let tool = Self.withAncestors(path).lazy.compactMap({ owner[$0] }).first { return [tool: item.bytes] }
            var room = item.bytes
            var inside: [ScanEverythingTool: UInt64] = [:]
            for tool in ScanEverythingTool.allCases {
                guard let bytes = below[path]?[tool], room > 0 else { continue }
                inside[tool] = min(bytes, room)
                room -= min(bytes, room)
            }
            return inside
        }

        /// After the whole tool was measured, so its own items never count against each other.
        mutating func add(_ items: [ScanEverythingFound.Item], of tool: ScanEverythingTool) {
            for item in items {
                let path = Self.clean(item.path)
                let line = Self.withAncestors(path)
                guard !line.contains(where: { owner[$0] != nil }) else { continue }
                let inside = below[path]?.values.reduce(UInt64(0)) { $0.saturatingAdd($1) } ?? 0
                owner[path] = tool
                let fresh = item.bytes > inside ? item.bytes - inside : 0
                for folder in line.dropFirst() { below[folder, default: [:]][tool, default: 0] &+= fresh }
            }
        }

        private static func clean(_ path: String) -> String {
            var path = path[...]
            while path.count > 1, path.hasSuffix("/") { path = path.dropLast() }
            return String(path)
        }

        /// The path, then every folder above it up to `/`.
        private static func withAncestors(_ path: String) -> [String] {
            var line = [path]
            var rest = path[...]
            while let slash = rest.lastIndex(of: "/"), slash > rest.startIndex {
                rest = rest[..<slash]
                line.append(String(rest))
            }
            if path != "/", path.hasPrefix("/") { line.append("/") }
            return line
        }
    }
}

/// The Everything sheet's words and rows, from plain values.
struct BoardEverythingSheet: Equatable {
    /// One tool while the scan runs.
    struct ScanRow: Equatable, Identifiable {
        let tool: ScanEverythingTool
        let step: ScanEverythingState.Step
        let detail: String
        /// Its size once it is done.
        let figure: String?

        var id: String { tool.id }
        var spoken: String { [tool.title, detail, figure.map(CleanSizeMark.spoken(written:))].compactMap { $0 }.joined(separator: ", ") }
    }

    /// One way in on the results: a tool with its size, or with why it has none.
    struct ResultRow: Equatable, Identifiable {
        let tool: ScanEverythingTool
        let name: String
        let words: String

        var id: String { tool.id }
        var spoken: String { "\(name), \(CleanSizeMark.spoken(written: words))" }
    }

    /// What the left card says of Smart Clean's ticks. Only `safe` is called safe.
    enum Ticks: Equatable {
        /// A scan's own ticks, all of it made again by apps and tools.
        case safe
        /// A scan's own ticks, with something only a person brings back (`CleanCatalog.notMadeAgain`).
        case scanned
        /// The person ticked some of it.
        case chosen

        var title: String { self == .safe ? safeTitle : chosenTitle }
        var line: String {
            switch self {
            case .safe: safeLine
            case .scanned: scannedLine
            case .chosen: chosenLine
            }
        }
    }

    struct Results: Equatable {
        /// `57.3 GB`; nil when nothing was found.
        let total: String?
        /// What Smart Clean has ticked; nil with nothing ticked.
        let ticked: String?
        let ticks: Ticks
        let toCheck: String?
        let rows: [ResultRow]
        let footnote: String?
        /// Why there may be more than the figures say, also when nothing was found.
        let notes: [String]
        /// What stands where the total would, when no tool that finished found anything.
        let noTotal: String
    }

    enum Content: Equatable {
        case scanning([ScanRow])
        case results(Results)
    }

    let caption: String
    let content: Content

    static let title = "Everything"
    static let action = "Scan Everything"
    static let seeResults = "Scan Results"
    static let found = "found"
    static let nothingDeleted = "Nothing is deleted yet"
    static let safeTitle = "Safe to clean"
    static let safeLine = "Apps and tools make these again"
    static let scannedLine = "Some of it may not come back by itself"
    static let chosenTitle = "Ticked in Smart Clean"
    static let chosenLine = "Some of it you ticked yourself"
    static let checkTitle = "For you to check"
    static let checkLine = "Open each one to choose"
    static let review = "Review and Clean…"
    static let canClose = "You can close this. The scan goes on."
    static let nothingFound = "Nothing to clean"
    static let nothingFinished = "Nothing was scanned"
    static let nothingYet = "Nothing found so far"
    static let unticked = "Smart Clean, not ticked"
    static let didNotFinish = "Did not finish"
    static let couldNotStart = "Could not start"
    static let scanningNow = "Scanning…"
    static let unreadLine = "Some folders could not be read or checked, so there may be more. Open a tool to see which."
    static let openAppsLine = "Open apps were skipped, so there may be more."
    /// A job elsewhere that held a tool's scan up, and what comes next for that scan.
    struct Waited: Hashable {
        enum Next: Int { case held, free, queued }
        /// "Homebrew", "the uninstall".
        let write: String
        let next: Next
    }

    /// Why `tools` have no size, and what to do about it.
    static func waitedLine(_ tools: [ScanEverythingTool], for waited: Waited) -> String {
        let one = tools.count == 1
        let next = switch waited.next {
        case .held: "Scan again when it’s done."
        case .free: "Scan again."
        case .queued: one ? "Its scan is next." : "Their scans are next."
        }
        return "\(one ? tools[0].title : "\(tools.count) tools") had to wait for \(waited.write), so there may be more. \(next)"
    }
    static let missingLine = "Not every tool finished, so there may be more."
    static let unknownLine = "Some sizes are not known yet, so there may be more."
    static let floorLine = "A size with + is at least that much."
    static let next = "Next"
    static let waiting = "Waiting"

    /// The top bar's button: the first press, the running scan, or its results.
    static func button(phase: ScanEverythingState.Phase, ended: Int) -> String {
        switch phase {
        case .idle: action
        case .running: "Scanning · \(ended) of \(ScanEverythingTool.allCases.count)"
        case .ended: seeResults
        }
    }

    /// The scan as it runs. `figures`: what each finished tool's own sheet says; `places`: what a running one is on.
    static func scanning(steps: [ScanEverythingTool: ScanEverythingState.Step], figures: [ScanEverythingTool: String], places: [ScanEverythingTool: String],
                         stopping: Bool) -> BoardEverythingSheet {
        let tools = ScanEverythingTool.allCases
        let next = tools.first { steps[$0, default: .waiting] == .waiting }
        let rows = tools.map { tool in
            let step = steps[tool, default: .waiting]
            let detail = switch step {
            case .waiting: stopping ? didNotFinish : tool == next ? Self.next : waiting
            case .running: places[tool] ?? tool.looksFor
            case .done: tool.looksFor
            case .unfinished: didNotFinish
            case .held: couldNotStart
            }
            return ScanRow(tool: tool, step: step, detail: detail, figure: step == .done ? figures[tool] ?? CleanFigure.sizeText(0) : nil)
        }
        let done = rows.filter { $0.step == .done }.count
        return BoardEverythingSheet(caption: stopping ? "stopping…" : "scanning · \(done) of \(tools.count) done", content: .scanning(rows))
    }

    /// The results. `totals` holds the tools that finished; `missing` says why each of the others has no size, and makes the total a floor;
    /// `waitedFor` names what held a missing one up.
    static func results(_ totals: ScanEverythingTotals, missing: [ScanEverythingTool: String], waitedFor: [ScanEverythingTool: Waited] = [:], ticks: Ticks, finishedAt: Date?, now: Date) -> BoardEverythingSheet {
        var sized: [(bytes: UInt64, row: ResultRow)] = []
        for part in totals.found {
            let smart = part.tool == .smartClean
            let bytes = smart ? part.bytes - min(part.ticked, part.bytes) : part.bytes
            guard bytes > 0 else { continue }
            let name = smart && part.ticked > 0 ? unticked : part.tool.title
            sized.append((bytes, ResultRow(tool: part.tool, name: name, words: CleanFigure.amount(bytes, mark: part.mark))))
        }
        // Largest first; the tools' own order breaks a tie.
        let order = Dictionary(uniqueKeysWithValues: ScanEverythingTool.allCases.enumerated().map { ($1, $0) })
        sized.sort { $0.bytes != $1.bytes ? $0.bytes > $1.bytes : order[$0.row.tool, default: 0] < order[$1.row.tool, default: 0] }
        let absent = ScanEverythingTool.allCases.compactMap { tool in missing[tool].map { ResultRow(tool: tool, name: tool.title, words: $0) } }
        let amount = { (bytes: UInt64, mark: CleanSizeMark) -> String? in bytes > 0 ? CleanFigure.amount(bytes, mark: mark) : nil }
        let mark = CleanSizeMark.combined([totals.mark, .floor(!missing.isEmpty)])
        var notes: [String] = []
        var held: [(waited: Waited, tools: [ScanEverythingTool])] = []
        for tool in ScanEverythingTool.allCases where missing[tool] != nil {
            guard let waited = waitedFor[tool] else { continue }
            if let index = held.firstIndex(where: { $0.waited == waited }) { held[index].tools.append(tool) } else { held.append((waited, [tool])) }
        }
        notes += held.map { waitedLine($0.tools, for: $0.waited) }
        if missing.keys.contains(where: { waitedFor[$0] == nil }) { notes.append(missingLine) }
        if totals.unread { notes.append(unreadLine) }
        // A tool with no size yet has no row, so its `+` may stand nowhere: the line then says it in words.
        let total = amount(totals.total, mark), ticked = amount(totals.ticked, totals.tickedMark), toCheck = amount(totals.toCheck, mark)
        let plus = ([total, ticked, toCheck].compactMap { $0 } + sized.map(\.row.words)).contains { $0.hasSuffix(CleanSizeMark.trailMark) }
        if notes.isEmpty, totals.found.contains(where: { $0.mark == .atLeast }) { notes.append(plus ? floorLine : unknownLine) }
        if totals.found.contains(where: \.skipsOpenApps) { notes.append(openAppsLine) }
        let tools = ScanEverythingTool.allCases.count
        let results = Results(total: total, ticked: ticked, ticks: ticks,
                              toCheck: toCheck, rows: sized.map(\.row) + absent, footnote: footnote(totals), notes: notes,
                              noTotal: absent.count == tools ? nothingFinished : nothingYet)
        let age = finishedAt.map { CleanLastScan.age(of: $0, at: now) }
        let caption = absent.isEmpty ? age.map { "scanned \($0)" } ?? ""
            : ["scanned \(tools - absent.count) of \(tools)", age].compactMap { $0 }.joined(separator: " · ")
        return BoardEverythingSheet(caption: caption, content: .results(results))
    }

    /// Why the total is less than the rows added up; nil when it is not.
    static func footnote(_ totals: ScanEverythingTotals) -> String? {
        guard totals.sharedBytes > 0 else { return nil }
        let size = CleanFigure.sizeText(totals.sharedBytes)
        let pairs = totals.shared
        if pairs.count == 1, let pair = pairs.first {
            return "\(size) is in both \(pair.first.title) and \(pair.second.title). The total counts it once."
        }
        return "\(size) is in more than one of these. The total counts it once."
    }
}
