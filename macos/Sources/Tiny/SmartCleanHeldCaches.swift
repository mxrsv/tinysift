import Foundation
import Observation
import TinyEngine

// The caches an open app holds back (spec 2026-12-25-held-app-caches): a line in the group they belong to, with the app, its size and the
// way to get it. Logic only; `SmartCleanHeldCachesView` draws it and `AppState` keeps the flow, so it outlives the sheet.
//
// Public API
//   HeldCachesSwitch            on in development and canary builds only
//   SmartCleanHeldCaches        what a scan left out per group, the line each app gets, and the header's `more` words
//   SmartCleanHeldFlow          one Quit or Stop at a time: it waits, then scans only what that app held

/// Whether a group lists what an open app holds back: on in development and canary builds, where the Develop menu turns it off and on;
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
        var id: String { process }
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

    /// `2.8 GB more if you quit Google Chrome`, over the held folders that have a button; nil when none has.
    static func more(_ categories: [FfiCleanCategory], lines: [Line]) -> String? {
        var seen: Set<String> = []
        let offered = lines.filter { ($0.action == .quit || $0.action == .stop || $0.action == .scan) && seen.insert($0.id).inserted }
        let processes = Set(offered.map(\.id))
        let total = bytes(categories.flatMap(\.held).filter { processes.contains($0.process) })
        let named = offered.filter { $0.held.bytes != nil }
        guard total > 0, let first = named.first else { return nil }
        let size = CleanCopy.bytes(total)
        if named.count == 1 {
            switch first.action {
            case .stop: return "\(size) more if you stop \(first.held.app)"
            case .scan: return "\(size) more if you scan again"
            default: return "\(size) more if you quit \(first.held.app)"
            }
        }
        return "\(size) more if you \(named.allSatisfy { $0.action == .quit } ? "quit" : "close") \(named.count) apps"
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

    /// The categories `process` held part of, for the scan once it is gone.
    static func scope(of process: String, in categories: [FfiCleanCategory]) -> [String] {
        categories.filter { category in
            category.status == .appRunning(app: process) || category.held.contains { $0.process == process }
        }.map(\.id)
    }
}

/// One Quit or Stop from a held line, then the scan of what that app held. It never cleans: the person still presses Clean.
@MainActor @Observable
final class SmartCleanHeldFlow {
    struct Work: Equatable {
        fileprivate let id = UUID()
        let process: String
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
    /// answers whether a scan finished.
    @discardableResult
    func start(_ line: SmartCleanHeldCaches.Line, groups: String, categories: @escaping @MainActor () -> [FfiCleanCategory],
               close: @escaping @MainActor (SmartCleanHeldCaches.Action) async -> Bool,
               scan: @escaping @MainActor ([String]) async -> Bool) -> Task<Void, Never>? {
        guard work == nil else { return nil }
        let process = line.held.process
        let stage: SmartCleanHeldCaches.Line.Work
        switch line.action {
        case .quit: stage = .quitting
        case .stop: stage = .stopping
        case .scan: stage = .scanning
        case .inUse, .none: return nil
        }
        let mine = Work(process: process, groups: groups, stage: stage)
        work = mine
        return Task {
            defer { if work?.id == mine.id { work = nil } }
            if line.action != .scan {
                // A Cancel during the wait takes back no quit already sent: when it lands, the line offers Scan.
                guard await close(line.action) else { return }
                gone.insert(process)
                tools[process] = nil
            }
            guard work?.id == mine.id else { return }
            work?.stage = .scanning
            // Read now: another scan may have replaced the results while the app was closing.
            let scope = SmartCleanHeldCaches.scope(of: process, in: categories())
            guard !scope.isEmpty else { gone.remove(process); return }
            if await scan(scope) {
                gone.remove(process)
                tools[process] = nil
            }
        }
    }

    /// The line's Cancel: nothing more happens for it. `stopScan` ends the scan it started.
    func cancel(stopScan: () -> Void) {
        guard let work else { return }
        self.work = nil
        if work.stage == .scanning { stopScan() }
    }
}
