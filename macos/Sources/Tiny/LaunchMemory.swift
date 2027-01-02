import Foundation
import Observation
import TinyEngine

// What the board said last, kept so its tiles have content the moment the app opens, and the sheets that scan again by themselves when
// they open (spec 2026-12-13-widget-board, D376). Logic only. Never sent anywhere.
//
// Public API
//   ReadyAtLaunchSwitch                  on in development and canary builds only
//   LaunchMemory                         the last reading of the tiles that kept none: Applications, Updates, Login Items and the Trash
//   KeptListStore.loadMemory(now:)       one more file beside the kept lists, with the same owner and the same 7 days
//   BoardApps.remembering(_:)            the Apps tab's tiles with the last figure, gray, where a reading is still on its way
//   AppState.boardAppsReading            what the Apps tab's tiles are made of
//   AppState.keepMemory(in:)             reads the stored file and keeps every later reading
//   AppState.rescanOnOpen(_:)            a sheet that was scanned before scans again as it opens, once a launch

/// Whether the board opens with what it said last and a sheet scans again as it opens: on in development and canary builds, where the
/// Develop menu turns it off and on; off in a release until the owner says it is on. Checks set `override`.
enum ReadyAtLaunchSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.readyAtLaunch) }
}

struct LaunchMemory: Codable, Equatable, Sendable {
    /// A reading and when it was taken. Each has its own time: one that stops coming must not live on through the others.
    struct Dated<Value: Codable & Equatable & Sendable>: Codable, Equatable, Sendable {
        let value: Value
        let at: Date

        func fresh(at now: Date) -> Dated? { now.timeIntervalSince(at) < CleanLastScan.freshFor ? self : nil }
    }

    struct Apps: Codable, Equatable, Sendable {
        let count: Int
        /// The largest apps' bundle paths, for the tile's icons.
        var icons: [String]
    }

    struct Updates: Codable, Equatable, Sendable {
        let count: Int
        /// A source was not asked or did not answer: `3+ ready`.
        let partly: Bool
        /// The bundle paths of the apps drawn on the tile, and how many there are in all.
        var marks: [String]
        let total: Int?
    }

    struct Trash: Codable, Equatable, Sendable {
        let bytes: UInt64
        let items: UInt64
        let mark: CleanSizeMark
    }

    /// Raised when the stored form changes: another version's file is deleted, never guessed at.
    static let currentVersion = 1

    var version = Self.currentVersion
    var apps: Dated<Apps>?
    var updates: Dated<Updates>?
    var loginItemsOn: Dated<Int>?
    var trash: Dated<Trash>?

    var isEmpty: Bool { apps == nil && updates == nil && loginItemsOn == nil && trash == nil }

    /// What of it still stands at `now`: nothing past 7 days, and no icon of an app that is gone.
    func standing(at now: Date, gone: ([String]) -> Set<String> = KeptList.gone) -> LaunchMemory {
        var left = LaunchMemory()
        left.apps = apps?.fresh(at: now)
        left.updates = updates?.fresh(at: now)
        left.loginItemsOn = loginItemsOn?.fresh(at: now)
        left.trash = trash?.fresh(at: now)
        let missing = gone((left.apps?.value.icons ?? []) + (left.updates?.value.marks ?? []))
        guard !missing.isEmpty else { return left }
        left.apps = left.apps.map { kept in
            var value = kept.value
            value.icons.removeAll(where: missing.contains)
            return Dated(value: value, at: kept.at)
        }
        left.updates = left.updates.map { kept in
            var value = kept.value
            value.marks.removeAll(where: missing.contains)
            return Dated(value: value, at: kept.at)
        }
        return left
    }

    /// A new reading, or the kept one where there is none. The same value is dated again once a day, so an unchanged Mac writes little.
    static func take<Value>(_ value: Value?, over kept: Dated<Value>?, now: Date) -> Dated<Value>? {
        guard let value else { return kept }
        if let kept, kept.value == value, abs(now.timeIntervalSince(kept.at)) < 86_400 { return kept }
        return Dated(value: value, at: now)
    }
}

extension KeptListStore {
    static let memoryName = "board"

    var memoryFile: URL { directory.appendingPathComponent("\(Self.memoryName).json") }

    /// What the board said last, as far as it still stands. A damaged file or another version's is deleted.
    func loadMemory(now: Date) -> LaunchMemory? {
        guard let data = try? Data(contentsOf: memoryFile) else { return nil }
        if let memory = try? JSONDecoder().decode(LaunchMemory.self, from: data), memory.version == LaunchMemory.currentVersion {
            let standing = memory.standing(at: now)
            if !standing.isEmpty { return standing }
        }
        removeMemory()
        return nil
    }

    func saveMemory(_ memory: LaunchMemory) throws { try write(JSONEncoder().encode(memory), to: memoryFile) }

    func removeMemory() { try? FileManager.default.removeItem(at: memoryFile) }
}

// MARK: The Apps tab

extension BoardApps {
    /// What the tab's tiles are made of, as the app's lists stand.
    struct Reading: Equatable {
        var installed = Count.reading
        var updates: Int?
        var loginItemsOn = Count.reading
        var outdated = Updates.reading
        var partly = false
        var marks: BoardTileMarks?
    }

    /// The same tiles, each one whose reading is still on its way showing what it said last, gray. A reading that failed says so.
    func remembering(_ memory: LaunchMemory?) -> BoardApps {
        guard let memory else { return self }
        return BoardApps(tiles: tiles.map { tile in
            guard tile.state == .warming else { return tile }
            switch tile.id {
            case Self.applicationsID: return memory.apps.map { tile.showing("\($0.value.count) \($0.value.count == 1 ? "app" : "apps")") } ?? tile
            case Self.loginItemsID: return memory.loginItemsOn.map { tile.showing("\($0.value) \(BoardFigure.on)") } ?? tile
            case Self.updatesID:
                guard let last = memory.updates?.value else { return tile }
                var tile = tile.showing(last.count == 0 ? Self.upToDate : "\(last.count)\(last.partly ? CleanSizeMark.trailMark : "") \(BoardFigure.ready)")
                if last.partly, last.count > 0 { tile.spokenFigure = "last at least \(last.count) \(BoardFigure.ready)" }
                if !last.marks.isEmpty { tile.marks = BoardTileMarks(marks: last.marks.map { .app($0) }, total: last.total) }
                return tile
            default: return tile
            }
        }, manage: manage)
    }
}

private extension BoardTileContent {
    /// The last figure, gray until the new one comes, its icons with it.
    func showing(_ figure: String) -> BoardTileContent {
        var tile = self
        tile.state = .rescanning(figure)
        tile.spokenFigure = "last \(figure)"
        tile.fromLastScan = true
        return tile
    }
}

extension AppState {
    var boardAppsReading: BoardApps.Reading {
        let installed: BoardApps.Count = switch uninstall.listing {
        case .loaded(let apps): .count(apps.count)
        case .failed: .failed
        case .idle, .loading, .waiting: LoadingShapes.counted(uninstall.sizing?.count)
        }
        // Newer versions from anywhere but Homebrew count once the Applications sheet has looked for them (D322).
        let others = releases?.found(in: uninstall.sizing ?? uninstall.apps, besides: cask.updates)
        // None found is only good news once the sources were asked and answered; one dead feed alone does not count (`incomplete`).
        let none: BoardApps.Updates = others == nil ? .unchecked : releases?.incomplete == true ? .failed : .count(0)
        func found(_ count: Int) -> BoardApps.Updates { count > 0 ? .count(count) : none }
        let listed: Int? = if case .loaded(let items) = cask.outdated { items.count } else { nil }
        let updates = listed.map { $0 + (others ?? 0) } ?? others
        let outdated: BoardApps.Updates = switch cask.outdated {
        case .loaded(let items): found(items.count + (others ?? 0))
        case .failed: others.map { $0 > 0 ? .count($0) : .failed } ?? .failed
        case .idle, .loading: cask.homebrew == .missing ? found(others ?? 0) : .reading
        }
        let on: BoardApps.Count = switch loginItems.phase {
        case .loaded: .count(loginItems.rows.filter(\.on).count)
        case .reading: loginItems.readAt == nil ? .reading : .count(loginItems.rows.filter(\.on).count)
        case .idle: .reading
        case .failed: .failed
        }
        return BoardApps.Reading(installed: installed, updates: updates, loginItemsOn: on, outdated: outdated, partly: updatesPartly,
                                 marks: updateMarks(updates ?? 0))
    }

    /// The apps with an update, as the Updates tile's icons (D366).
    private func updateMarks(_ count: Int) -> BoardTileMarks? {
        guard count > 0 else { return nil }
        let apps = uninstall.sizing ?? uninstall.apps
        let paths = cask.updates.compactMap(\.appPath) + (releases?.offered(in: apps, besides: cask.updates).map(\.path) ?? [])
        return BoardTileMarks.updates(paths: paths, apps: apps, count: count)
    }

    /// The largest installed apps' bundles: as read, or the last ones until the sizes, which order them, are in.
    var boardAppIcons: [String] { largestApps ?? boardMemory?.apps?.value.icons ?? [] }

    private var largestApps: [String]? {
        guard case .loaded(let apps) = uninstall.listing else { return nil }
        return apps.sorted { ($1.sizeBytes, $0.path) < ($0.sizeBytes, $1.path) }.prefix(BoardGrid.detailApps).map(\.path)
    }

    /// What the tiles may show from before; nil with the switch off.
    var boardMemory: LaunchMemory? { ReadyAtLaunchSwitch.isOn ? launchMemory : nil }

    // MARK: Keeping it

    /// Reads the stored file and keeps what the tiles read from now on. The app calls it at launch, after `keepLists`; scenes keep nothing.
    func keepMemory() {
        guard ReadyAtLaunchSwitch.isOn, let keptListStore else { return }
        launchMemory = keptListStore.loadMemory(now: folderClock())
        trackMemory()
    }

    /// Keeps each figure that was read; one still on its way or failed leaves the last.
    func recordMemory() {
        guard ReadyAtLaunchSwitch.isOn, let store = keptListStore else { return }
        let now = folderClock()
        let reading = boardAppsReading
        var next = launchMemory ?? LaunchMemory()
        if let icons = largestApps, case .count(let count) = reading.installed {
            next.apps = LaunchMemory.take(.init(count: count, icons: icons), over: next.apps, now: now)
        }
        if case .count(let count) = reading.outdated {
            let marks = (reading.marks?.marks ?? []).compactMap { mark -> String? in if case .app(let path) = mark { path } else { nil } }
            next.updates = LaunchMemory.take(.init(count: count, partly: reading.partly, marks: marks, total: reading.marks?.total), over: next.updates, now: now)
        }
        // The sources now say nothing for sure, so a count from before them is no longer what the board said last.
        if reading.outdated == .unchecked { next.updates = nil }
        if case .loaded = loginItems.phase, case .count(let on) = reading.loginItemsOn {
            next.loginItemsOn = LaunchMemory.take(on, over: next.loginItemsOn, now: now)
        }
        if case let .holds(bytes, items, mark) = trash.phase {
            next.trash = LaunchMemory.take(.init(bytes: bytes, items: items, mark: mark), over: next.trash, now: now)
        }
        guard next != (launchMemory ?? LaunchMemory()) else { return }
        launchMemory = next
        // A file that cannot be written costs the next launch its figures, nothing else.
        try? store.saveMemory(next)
    }

    private func trackMemory() {
        withObservationTracking {
            _ = boardAppsReading
            _ = largestApps
            _ = trash.phase
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.recordMemory()
                self?.trackMemory()
            }
        }
    }

    /// `Reset all settings`, with the kept lists.
    func forgetMemory() {
        launchMemory = nil
        keptListStore?.removeMemory()
    }

    // MARK: A sheet that scans as it opens

    /// A tool scanned before shows its last list as its sheet opens and scans again behind it, so the list on screen becomes today's with
    /// no press (amends D94, which still holds for a tool never scanned). Once a launch, and never after a scan the person ran or stopped
    /// in this one. It needs Full Disk Access seen as on: without it a scan makes macOS ask for folders, which only a press may do.
    @discardableResult
    func rescanOnOpen(_ own: RunningScan) -> Task<Void, Never>? {
        guard ReadyAtLaunchSwitch.isOn, keptListStore != nil, readsEverything, !rescannedOnOpen.contains(own), scannedOnlyBefore(own),
              scanJob(for: own) == nil, !queuedScans.contains(own) else { return nil }
        let scan: Task<Void, Never>? = switch own {
        case .clean: clean.scan(categoryIDs: clean.smartScanIDs)
        case .largeFiles: largeFiles.scan(in: nil)
        case .duplicates: duplicates.scan(in: nil)
        case .projects: projects.scan()
        case .browsers: browsers.scan()
        default: nil
        }
        // One that could not start is tried again the next time the sheet opens.
        if scan != nil { rescannedOnOpen.insert(own) }
        return scan
    }

    /// An earlier launch scanned `own` on the whole home and this one has not yet.
    private func scannedOnlyBefore(_ own: RunningScan) -> Bool {
        func only(_ screen: Screen) -> Bool {
            foundTotals[screen.rawValue] != nil && pageFound(screen) == .notScanned && !foundRescanned.contains(screen.rawValue)
        }
        return switch own {
        case .clean:
            smartCleanFolder == nil && clean.lastScan != nil && clean.discovery == nil && clean.phase == .idle && clean.scanFailure == nil
                && !clean.scanCancelled && !clean.scanBlocked && !clean.reviewing
        case .largeFiles: largeFilesFolder == nil && only(.largeFiles)
        case .duplicates: duplicatesFolder == nil && only(.duplicates)
        case .projects: only(.projects)
        case .browsers: only(.browsers)
        default: false
        }
    }
}

extension RunningScan {
    /// The page whose kept figure this scan replaces.
    var foundScreen: AppState.Screen? {
        switch self {
        case .largeFiles: .largeFiles
        case .duplicates: .duplicates
        case .projects: .projects
        case .browsers: .browsers
        default: nil
        }
    }
}
