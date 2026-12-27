import Foundation
import Observation
import TinyEngine

// The caches an open app holds back (spec 2026-12-25-held-app-caches): Clean leaves them alone, and one line of its
// confirmation says how many apps it skips; its Show names each with its size and its Quit. The list has that line only when nothing in it
// can be ticked. Logic only; `ConfirmDialogCard` and `SmartCleanHeldCachesView` draw them and `AppState` keeps the flow, so it outlives the
// sheet.
//
// Public API
//   HeldCachesSwitch            on in development and canary builds only
//   SmartCleanHeldCaches        what a scan left out, per group and per app, the confirmation's line and rows
//   SmartCleanHeldFlow          one Quit or Stop at a time: it waits, then scans only what that app held

/// Whether Smart Clean says what open apps hold back: on in development and canary builds, where the Develop menu turns it off and on;
/// off in a release until the owner says it is on. Checks and scenes set `override`.
enum HeldCachesSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.heldCaches) }
}

enum SmartCleanHeldCaches {
    /// The categories that say a running app's folder was left out while the switch is off: two did before core reported it as held.
    private static let toldAsRefused: Set<String> = ["electron-app-caches", "dev-tool-caches", "sandbox-caches", "group-caches", "app-offline-data"]

    private static let cardsOfTheirOwn: Set<String> = ["group-caches", "app-offline-data"]

    /// `categories` while the switch is off: no held folder, and the words such a category had before (`Linear is running`), one per app.
    static func withoutHeld(_ categories: [FfiCleanCategory]) -> [FfiCleanCategory] {
        categories.map { category in
            guard !category.held.isEmpty else { return category }
            var category = category
            // A group with nothing else in it draws no refused line: say its app is open, never that nothing was found.
            if cardsOfTheirOwn.contains(category.id), category.candidates.isEmpty, category.status == .found {
                category.status = .appRunning(app: category.held[0].process)
            } else if toldAsRefused.contains(category.id) {
                var seen: Set<String> = []
                category.refused += category.held.filter { seen.insert($0.process).inserted }
                    .map { FfiRefusedPath(path: $0.path, reason: "\($0.process) is running") }
            }
            category.held = []
            return category
        }
    }

    /// `categories` without the held and locked folders a Kept rule covers or lies inside: nothing would free any of them.
    static func withoutKept(_ categories: [FfiCleanCategory], rules: [FfiProtectionRule]) -> [FfiCleanCategory] {
        guard !rules.isEmpty else { return categories }
        return categories.map { category in
            guard !category.held.isEmpty || !category.locked.isEmpty else { return category }
            var category = category
            func isKept(_ path: String) -> Bool {
                rules.contains { CleanState.contains($0.path, path) || CleanState.contains(path, $0.path) }
            }
            category.held.removeAll { isKept($0.path) }
            category.locked.removeAll { isKept($0.path) }
            return category
        }
    }

    /// One app or background tool holding part of one group.
    struct Held: Equatable, Identifiable {
        /// Core's process name.
        let process: String
        /// Its Dock name.
        let app: String
        /// What it held at the scan; nil when the scan skipped a whole category, which core does not size.
        let bytes: UInt64?
        /// Other processes of the same name that hold more (`claude`, which `Claude` runs): one row for them all.
        var others: [String] = []
        var id: String { process }
        var processes: [String] { [process] + others }
    }

    /// What can be done about a held app now.
    enum Action: Equatable {
        /// An app with a window: `Quit…`.
        case quit
        /// A background tool TinySift can stop: `Stop…`.
        case stop
        /// That tool is in use by a build: no button.
        case inUse
        /// It is gone since the scan: `Scan`.
        case scan
        /// A helper or a tool with no stop command: its line and size alone.
        case none
    }

    struct Line: Equatable, Identifiable {
        let held: Held
        let action: Action
        /// Its Quit or Stop is under way, or what it held is being scanned.
        var working: Work?
        var id: String { held.process }

        enum Work: Equatable { case quitting, stopping, scanning }

        /// Something can be done about it now: the confirmation counts and names it.
        var isOffered: Bool { action == .quit || action == .stop || action == .scan }

        /// The row's words.
        var text: String {
            switch working {
            case .quitting: return "Quitting \(held.app)…"
            case .stopping: return "Stopping \(held.app)…"
            case .scanning: return "Scanning what \(held.app) held…"
            case nil: break
            }
            switch action {
            case .quit, .none: return "\(held.app) is open"
            case .stop: return "\(held.app) runs in the background"
            case .inUse: return "\(held.app) is in use by a build"
            case .scan: return "\(held.app) is closed"
            }
        }

        var button: String? {
            if working != nil { return "Cancel" }
            switch action {
            case .quit: return "Quit…"
            case .stop: return "Stop…"
            case .scan: return "Scan"
            case .inUse, .none: return nil
            }
        }

        /// The button for VoiceOver and its tooltip, with the app's name.
        var buttonSpoken: String? {
            if working != nil { return "Cancel waiting for \(held.app)" }
            switch action {
            case .quit: return "Quit \(held.app)"
            case .stop: return "Stop \(held.app)"
            case .scan: return "Scan what \(held.app) held"
            case .inUse, .none: return nil
            }
        }
    }

    /// Per card, the apps holding part of it, largest first; an app with no size comes last. A card over the same categories as another
    /// (Recent Projects) lists none, so no line is drawn twice.
    @MainActor static func byCard(categories: [FfiCleanCategory], entries: [CleanCatalog.SmartEntry], appName: OpenAppName) -> [String: [Held]] {
        let byID = Dictionary(categories.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var cards: [String: [Held]] = [:]
        for entry in entries where entry.part == .idle {
            var folders: [String: [FfiHeldCache]] = [:], order: [String] = []
            for category in entry.card.categoryIDs.compactMap({ byID[$0] }) {
                if case .appRunning(let app) = category.status, folders[app] == nil { folders[app] = []; order.append(app) }
                for folder in category.held {
                    if folders[folder.process] == nil { order.append(folder.process) }
                    folders[folder.process, default: []].append(folder)
                }
            }
            guard !order.isEmpty else { continue }
            let held = order.map { process -> Held in
                // A scan that did not measure says 0, never a size: a measured folder has bytes.
                let size = bytes(folders[process] ?? [])
                return Held(process: process, app: name(process, appName: appName), bytes: size == 0 ? nil : size)
            }
            cards[entry.card.id] = held.enumerated()
                .sorted { ($0.element.bytes ?? 0, $1.offset) > ($1.element.bytes ?? 0, $0.offset) }.map(\.element)
        }
        return cards
    }

    /// A tool keeps the name its command has: `sccache`, never `Sccache`.
    @MainActor static func name(_ process: String, appName: OpenAppName) -> String {
        process == process.lowercased() && appName.bundleName(process) == nil ? process : appName(process)
    }

    /// The folders' size, one inside another counted once: Chrome's caches are in Browser Caches and, by their folder, in App Caches.
    static func bytes(_ folders: [FfiHeldCache]) -> UInt64 {
        var kept: [FfiHeldCache] = []
        for folder in folders.sorted(by: { $0.path.count < $1.path.count })
        where !kept.contains(where: { folder.path == $0.path || folder.path.hasPrefix($0.path + "/") }) {
            kept.append(folder)
        }
        return kept.reduce(0) { $0.saturatingAdd($1.sizeBytes) }
    }

    /// One open app with everything it holds that a Clean would take, in every group.
    struct OpenApp: Equatable, Identifiable {
        let line: Line
        /// The groups its caches are in, in the list's order.
        let groups: [String]
        var id: String { line.id }
    }

    /// The categories whose items a scan ticks. What an app holds in another (Offline Site Data) is no reason to quit it: nothing of it
    /// would join the total.
    static func ticked(_ categories: [FfiCleanCategory]) -> [FfiCleanCategory] {
        categories.filter { CleanCatalog.startsSelected.contains($0.id) && !CleanCatalog.ticksSafeItemsOnly.contains($0.id) }
    }

    /// `categories` whose held folders a Clean would take, of those the list shows.
    static func offered(_ categories: [FfiCleanCategory], entries: [CleanCatalog.SmartEntry]) -> [FfiCleanCategory] {
        let shown = Set(entries.filter { $0.part == .idle }.flatMap(\.card.categoryIDs))
        return ticked(categories).filter { shown.contains($0.id) }
    }

    /// The open apps that hold back something a Clean would take, largest first; one with no size comes last.
    @MainActor static func apps(categories: [FfiCleanCategory], entries: [CleanCatalog.SmartEntry], appName: OpenAppName,
                                line: (Held) -> Line) -> [OpenApp] {
        let ticked = offered(categories, entries: entries)
        let cards = byCard(categories: ticked, entries: entries, appName: appName)
        var groups: [String: [String]] = [:], names: [String: String] = [:], order: [String] = []
        for entry in entries where entry.part == .idle {
            for held in cards[entry.card.id] ?? [] {
                if groups[held.process] == nil { order.append(held.process) }
                groups[held.process, default: []].append(CleanCatalog.cardNames[entry.card.id] ?? entry.card.title)
                names[held.process] = held.app
            }
        }
        let folders = Dictionary(grouping: ticked.flatMap(\.held), by: \.process)
        func app(_ process: String, others: [String] = []) -> OpenApp {
            let all = [process] + others
            let size = bytes(all.flatMap { folders[$0] ?? [] })
            let cards = all.flatMap { groups[$0] ?? [] }
            return OpenApp(line: line(Held(process: process, app: names[process] ?? process, bytes: size == 0 ? nil : size, others: others)),
                           groups: cards.enumerated().filter { cards.firstIndex(of: $0.element) == $0.offset }.map(\.element))
        }
        var apps: [OpenApp] = [], alike: [String: [String]] = [:]
        for single in order.map({ app($0) }) {
            let name = single.line.held.app.lowercased()
            // Only apps in the same state: a tool of the same name in a terminal is not the app's.
            guard single.line.action == .quit || single.line.action == .scan else { apps.append(single); continue }
            alike["\(name) \(single.line.action)", default: []].append(single.id)
        }
        for processes in alike.values {
            let main = processes.first { names[$0] != names[$0]?.lowercased() } ?? processes[0]
            apps.append(app(main, others: processes.filter { $0 != main }))
        }
        // By name between equals: a dictionary's order is not the list's.
        apps.sort { $0.id < $1.id }
        return apps.enumerated().sorted { ($0.element.line.held.bytes ?? 0, $1.offset) > ($1.element.line.held.bytes ?? 0, $0.offset) }
            .map(\.element)
    }

    /// Clean's confirmation with one line for the open apps it leaves alone; Show lists them, and each can be closed first. `added`: what
    /// the last one closed brought in. `note`: why one did not close. `open`: it comes back from that list, so the rows show at once.
    /// Emptying the Trash alone (`sections`) takes nothing an app could hold, so it says nothing of them.
    static func confirmation(_ base: ConfirmationCopy, apps: [OpenApp], added: String? = nil, note: String? = nil, open: Bool = false,
                             icon: (String) -> String? = { _ in nil }) -> ConfirmationCopy {
        let offered = base.sections.isEmpty ? apps.filter(\.line.isOffered) : []
        var copy = base
        copy.added = added
        copy.appsNote = note
        guard !offered.isEmpty else { return copy }
        copy.appsLine = skipped(offered)
        copy.appsOpen = open
        copy.apps = offered.map { app in
            let state: String? = switch app.line.action {
            case .stop: "Runs in the background"
            case .scan: "Closed since the scan"
            case .quit, .inUse, .none: nil
            }
            return ConfirmationCopy.App(id: app.id, name: app.line.held.app,
                                        caption: ([state].compactMap { $0 } + [SmartCleanCards.list(app.groups)]).joined(separator: " · "),
                                        size: app.line.held.bytes.map(CleanCopy.bytes), button: app.line.button ?? "",
                                        spoken: app.line.buttonSpoken ?? "", icon: icon(app.id))
        }
        return copy
    }

    /// `6 open apps skipped · 1.3 GB`, the one line that says what Clean leaves alone; nil when nothing can be done about any of it. An app
    /// with no size is counted and adds none.
    static func skipped(_ apps: [OpenApp]) -> String? {
        let offered = apps.filter(\.line.isOffered)
        guard let first = offered.first else { return nil }
        let words = offered.count > 1 ? "\(offered.count) open apps skipped"
            : first.line.action == .quit ? "1 open app skipped" : "\(first.line.held.app) skipped"
        let total = offered.compactMap(\.line.held.bytes).reduce(UInt64(0)) { $0.saturatingAdd($1) }
        return total > 0 ? "\(words) · \(CleanCopy.bytes(total))" : words
    }

    /// Clean's confirmation comes back once the app is gone and read, and after an answer that left it open. Not after a Cancel, a scan
    /// that did not finish, which the sheet says, or while another question stands.
    static func asksAgain(after end: SmartCleanHeldFlow.End, refused: AppQuitResult?) -> Bool {
        switch end {
        case .scanned, .nothingHeld: true
        case .notClosed: refused != .blocked
        case .notScanned, .cancelled: false
        }
    }

    /// Why the app is still open, under the rows; nil when the person answered Cancel.
    static func stayedOpen(_ app: String, _ result: AppQuitResult?) -> String? {
        switch result {
        case .stillOpen?: "\(app) is still open. It may be asking you something."
        case .unconfirmed?: "\(app) is still open."
        case .refused(let why)?: why
        case .gone?, .declined?, .blocked?, nil: nil
        }
    }

    /// What `processes` held in `before` and a scan has ticked since: its own folders, or everything in a category it kept back whole. Other
    /// ticks made meanwhile are not its.
    static func freed(by processes: [String], before: [FfiCleanCategory], now: [FfiCleanCategory], ticked: Set<String>) -> UInt64 {
        let whole = Set(before.filter { isWhole($0, by: processes) }.map(\.id))
        let paths = Dictionary(before.map { ($0.id, $0.held.filter { processes.contains($0.process) }.map(\.path)) }, uniquingKeysWith: { first, _ in first })
        return bytes(now.flatMap { category in
            category.candidates.filter { item in
                ticked.contains(item.id) && (whole.contains(category.id)
                    || (paths[category.id] ?? []).contains { CleanState.contains($0, item.path) || CleanState.contains(item.path, $0) })
            }.map { FfiHeldCache(path: $0.path, process: "", sizeBytes: $0.sizeBytes) }
        })
    }

    /// `Added 2.1 GB from Google Chrome`; nil when nothing it held was ticked.
    static func added(from app: String, bytes: UInt64) -> String? {
        bytes > 0 ? "Added \(CleanCopy.bytes(bytes)) from \(app)" : nil
    }

    /// What a held process can be asked now. `running`: the app groups of the last process sample; empty before the first one.
    /// `tool`: core's word on the process; nil until it answered. `gone`: it quit after the scan, before core answered again.
    static func action(_ process: String, running: [AppGroup], tool: FfiToolState?, gone: Bool) -> Action {
        if SmartCleanHeldQuitRules.groups(named: [process], in: running) != nil { return .quit }
        switch tool {
        case .stoppable?: return .stop
        case .inUse?: return .inUse
        case .notRunning?: return .scan
        case .unsupported?: return .none
        case .unknown?, nil: return gone ? .scan : .none
        }
    }

    private static func isWhole(_ category: FfiCleanCategory, by processes: [String]) -> Bool {
        guard case .appRunning(let app) = category.status else { return false }
        return processes.contains(app)
    }

    /// The categories `processes` held part of, for the scan once the app is gone.
    static func scope(of processes: [String], in categories: [FfiCleanCategory]) -> [String] {
        categories.filter { category in
            isWhole(category, by: processes) || category.held.contains { processes.contains($0.process) }
        }.map(\.id)
    }
}

/// One Quit or Stop, then the scan of what that app held. It never cleans: the person still presses Clean.
@MainActor @Observable
final class SmartCleanHeldFlow {
    /// How one ended, for the confirmation that comes back after it.
    enum End: Equatable {
        /// Still open: declined, refused or timed out. Nothing was scanned.
        case notClosed
        /// The app is gone and what it held was scanned.
        case scanned
        /// Gone, and another scan had already read what it held.
        case nothingHeld
        /// Gone, but its scan could not start, failed or was stopped.
        case notScanned
        /// The person pressed Cancel.
        case cancelled
    }

    struct Work: Equatable {
        fileprivate let id = UUID()
        let process: String
        fileprivate let processes: [String]
        /// The groups that get what it held, as the footer names them.
        let groups: String
        var stage: SmartCleanHeldCaches.Line.Work
    }

    private(set) var work: Work?
    /// Processes that were gone when their wait or scan was cancelled: their line offers Scan.
    private(set) var gone: Set<String> = []
    /// Core's word on each held process that is no app.
    private(set) var tools: [String: FfiToolState] = [:]

    /// `Adding Browser Caches`, the footer's words while Clean waits.
    var adding: String? { work.map { "Adding \($0.groups)" } }

    func line(_ held: SmartCleanHeldCaches.Held, running: [AppGroup]) -> SmartCleanHeldCaches.Line {
        SmartCleanHeldCaches.Line(held: held, action: SmartCleanHeldCaches.action(held.process, running: running, tool: tools[held.process],
                                                                                gone: gone.contains(held.process)),
                                  working: work?.process == held.process ? work?.stage : nil)
    }

    /// Reads what can be done about each held process that is no running app, or that it is gone.
    func readTools(_ processes: [String], state: (String) async -> FfiToolState) async {
        for process in processes {
            let now = await state(process)
            guard !Task.isCancelled else { return }
            if tools[process] != now { tools[process] = now }
        }
    }

    /// The line's button. `close` asks and ends the app or tool, and answers whether it is gone; `scan` scans the given categories, and
    /// answers whether a scan finished. `ended` runs last, with the line free again.
    @discardableResult
    func start(_ line: SmartCleanHeldCaches.Line, groups: String, categories: @escaping @MainActor () -> [FfiCleanCategory],
               close: @escaping @MainActor (SmartCleanHeldCaches.Action) async -> Bool,
               scan: @escaping @MainActor ([String]) async -> Bool,
               ended: @escaping @MainActor (End) -> Void = { _ in }) -> Task<Void, Never>? {
        guard work == nil else { return nil }
        let process = line.held.process
        let stage: SmartCleanHeldCaches.Line.Work
        switch line.action {
        case .quit: stage = .quitting
        case .stop: stage = .stopping
        case .scan: stage = .scanning
        case .inUse, .none: return nil
        }
        let mine = Work(process: process, processes: line.held.processes, groups: groups, stage: stage)
        work = mine
        return Task {
            let end = await run(mine, action: line.action, categories: categories, close: close, scan: scan)
            // A Cancel, or a later line after one, means this end is nobody's any more.
            let isMine = work?.id == mine.id
            if isMine { work = nil }
            ended(isMine ? end : .cancelled)
        }
    }

    private func run(_ mine: Work, action: SmartCleanHeldCaches.Action, categories: @MainActor () -> [FfiCleanCategory],
                     close: @MainActor (SmartCleanHeldCaches.Action) async -> Bool, scan: @MainActor ([String]) async -> Bool) async -> End {
        let process = mine.process
        if action != .scan {
            // A Cancel during the wait takes back no quit already sent: when it lands, the line offers Scan.
            guard await close(action) else { return .notClosed }
            gone.insert(process)
            tools[process] = nil
        }
        guard work?.id == mine.id else { return .cancelled }
        work?.stage = .scanning
        // Read now: another scan may have replaced the results while the app was closing.
        let scope = SmartCleanHeldCaches.scope(of: mine.processes, in: categories())
        guard !scope.isEmpty else { gone.remove(process); return .nothingHeld }
        guard await scan(scope) else { return .notScanned }
        gone.remove(process)
        tools[process] = nil
        return .scanned
    }

    /// The line's Cancel: nothing more happens for it. `stopScan` ends the scan it started.
    func cancel(stopScan: () -> Void) {
        guard let work else { return }
        self.work = nil
        if work.stage == .scanning { stopScan() }
    }
}
