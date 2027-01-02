import Foundation
import Observation
import TinyEngine

/// What a Clean page's last finished scan found, in bytes and with its bound.
struct FoundTotal: Equatable {
    let bytes: UInt64
    let mark: CleanSizeMark
}

/// Where a page stands for the sidebar's figure: never scanned, scanning now, a scan that failed, one the person stopped, or a finished
/// scan with its total (`nil` when it found nothing), or one that found nothing while macOS kept a browser private (`needsAccess`, Browsers
/// alone). The sidebar treats a stop as a failure (a blank row, the kept total forgotten); the board does not, so a stopped scan's tile never reads `Scan failed` (widget-board D150).
enum PageFound: Equatable {
    case notScanned, scanning, lost, stopped, needsAccess
    case found(FoundTotal?)
}

/// Each page's last found total, kept across launches for `CleanLastScan.freshFor` (spec 2026-12-08-sidebar-figures, S2 and the owner's
/// answer to open question 1). One `CleanLastScan` per page, keyed by the screen's name, and one for Xcode's part of Projects
/// (`AppState.xcodeBuildKey`): never a path or item.
enum SidebarFoundStore {
    static let defaultsKey = "sidebarFoundTotals"

    /// Set once Large Files' total no longer counts what only another app can remove: one kept by 0.17.0 or before may, so it is dropped.
    static let movableOnlyKey = "sidebarFoundTotals.largeFilesMovableOnly"

    static func load(from defaults: UserDefaults) -> [String: CleanLastScan] {
        var totals = defaults.data(forKey: defaultsKey).flatMap { try? JSONDecoder().decode([String: CleanLastScan].self, from: $0) } ?? [:]
        if !defaults.bool(forKey: movableOnlyKey) {
            totals[AppState.Screen.largeFiles.rawValue] = nil
            save(totals, to: defaults)
            defaults.set(true, forKey: movableOnlyKey)
        }
        return totals
    }

    static func save(_ totals: [String: CleanLastScan], to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(totals) else { return }
        defaults.set(data, forKey: defaultsKey)
    }
}

extension AppState {
    /// The pages whose sidebar figure is their own scan's found total.
    static let foundScreens: [Screen] = [.largeFiles, .duplicates, .projects, .browsers]

    /// A page's standing now, read from its own state.
    func pageFound(_ screen: Screen) -> PageFound {
        switch screen {
        case .largeFiles:
            switch largeFiles.phase {
            case .idle: return .notScanned
            case .scanning: return .scanning
            case .failed: return .lost
            case .cancelled: return .stopped
            case .found: return .found(Self.total(largeFiles.foundTotal))
            }
        case .duplicates:
            switch duplicates.phase {
            case .notScanned: return .notScanned
            case .scanning: return .scanning
            case .failed: return .lost
            case .empty: return .found(nil)
            case .results, .confirming, .moving, .done: return .found(Self.total(duplicates.foundFigure))
            }
        case .projects:
            switch projects.phase {
            case .idle: return .notScanned
            case .scanning: return .scanning
            case .failed: return .lost
            case .ready:
                let totals = projects.totals
                return .found(Self.total(bytes: totals.pickedBytes.saturatingAdd(totals.staysBytes), mark: .exact))
            }
        case .browsers:
            // A scan that failed over an earlier list leaves that list and its total (D291).
            if browsers.showsEarlierList { return browsers.needsAccess ? .needsAccess : .found(browsers.foundTotal) }
            // Only this page's own scan hides the figure (status-display SR1); Smart Clean's scans are never this page's (IS1).
            if browsers.ownScanRunning { return .scanning }
            switch browsers.phase {
            case .idle: return .notScanned
            case .scanning: return .scanning
            case .failed: return .lost
            case .ready: return browsers.needsAccess ? .needsAccess : .found(browsers.foundTotal)
            }
        default:
            return .notScanned
        }
    }

    private static func total(_ figure: LargeFilesFigure) -> FoundTotal? { total(bytes: figure.bytes, mark: figure.mark) }

    private static func total(bytes: UInt64, mark: CleanSizeMark) -> FoundTotal? { bytes > 0 ? FoundTotal(bytes: bytes, mark: mark) : nil }

    /// The sidebar's figure for a page with a scan of its own: this session's finished scan, else the last one kept for 7 days. A scan
    /// that runs, failed or was stopped leaves the row blank, never a partial figure; a list a stopped scan gave back shows its total again.
    func foundFigure(of screen: Screen) -> String? {
        switch pageFound(screen) {
        case .found(let total):
            return total.map { SmartCleanBand.sidebarFigure(bytes: $0.bytes, mark: $0.mark) }
        case .scanning, .lost, .stopped, .needsAccess:
            return nil
        case .notScanned:
            guard let kept = foundTotals[screen.rawValue], kept.bytes > 0, kept.standing(at: folderClock()) != .stale else { return nil }
            return SmartCleanBand.sidebarFigure(bytes: kept.bytes, mark: kept.mark)
        }
    }

    /// When the list a page shows was scanned, for the pages whose list comes back after a stopped scan: its total keeps that date, so a
    /// stopped scan never reads as a finished one.
    private func foundScannedAt(_ screen: Screen) -> Date? {
        switch screen {
        case .largeFiles: largeFiles.scannedAt
        case .duplicates: duplicates.scannedAt
        case .projects: projects.scannedAt
        case .browsers: browsers.scannedAt
        default: nil
        }
    }

    /// Keeps what the pages now say: a finished scan's total replaces the kept one, a failed or discarded one drops it. Run when a page's
    /// state changes (`trackFound`); a check calls it directly.
    func recordFound() {
        var next = foundTotals
        let now = folderClock()
        for screen in Self.foundScreens {
            let key = screen.rawValue
            switch pageFound(screen) {
            case .scanning:
                foundRescanned.insert(key)
            case .lost, .stopped:
                foundSeen.remove(key)
                // A scan that failed or was stopped changed nothing on disk: with a list to open onto, the last one keeps its figure.
                if keptLists[key] == nil { next[key] = nil }
            case .needsAccess:
                // Nothing was found and not all was read: a zero kept from it would say `Nothing to clean` after a relaunch, and an older figure is no longer true.
                foundSeen.remove(key)
                foundRescanned.remove(key)
                next[key] = nil
            case .notScanned:
                // Duplicates, Projects and Browsers come back here from a first scan that was stopped, which `foundRescanned` still holds.
                if keptLists[key] != nil, foundRescanned.contains(key) {
                    foundSeen.remove(key)
                    continue
                }
                // A page that had results and has none now was discarded; one never scanned this session keeps what was kept.
                if foundSeen.remove(key) != nil { next[key] = nil }
            case .found(let found):
                // Reset deleted this scan's list and figure: only a scan that finished since keeps one again, not one that was stopped.
                if let forgotten = foundForgotten[key], forgotten == keptScanDate(screen) {
                    foundRescanned.remove(key)
                    continue
                }
                foundSeen.insert(key)
                // A scan that found nothing is kept too, at zero, so its tile says `Nothing to clean` after a relaunch, never that it was
                // not scanned (widget-board D251); the sidebar reads only a kept total above zero.
                let total = found ?? FoundTotal(bytes: 0, mark: .exact)
                let same = next[key].map { $0.bytes == total.bytes && $0.mark == total.mark } ?? false
                let scannedAt = foundScannedAt(screen) ?? keptScanDate(screen)
                if same, !foundRescanned.contains(key), scannedAt == nil || next[key]?.finishedAt == scannedAt {
                    // Another copy to keep in Duplicates changes a row's words and path, not the total.
                    if keptLists[key] == nil || screen == .duplicates { keepList(screen, figure: next[key]) }
                    continue
                }
                foundRescanned.remove(key)
                next[key] = CleanLastScan(bytes: total.bytes, isLowerBound: total.mark == .atLeast, finishedAt: scannedAt ?? now,
                                          isUpperBound: total.mark == .upTo ? true : nil)
                keepList(screen, figure: next[key])
            }
            if next[key] == nil, keptLists[key] != nil { dropKeptList(screen) }
        }
        // Xcode's part follows the Projects total it belongs to: same scan, same date, gone with it.
        if let projectsTotal = next[Screen.projects.rawValue] {
            if case .found = pageFound(.projects) {
                next[Self.xcodeBuildKey] = projects.xcodeBuildBytes.map {
                    CleanLastScan(bytes: $0, isLowerBound: false, finishedAt: projectsTotal.finishedAt)
                }
            }
        } else {
            next[Self.xcodeBuildKey] = nil
        }
        guard next != foundTotals else { return }
        foundTotals = next
        SidebarFoundStore.save(next, to: defaults)
    }

    static let xcodeBuildKey = "projects.xcode"

    /// Smart Clean's line for Xcode's DerivedData, from Projects' last scan; nil with no Xcode on this Mac or when that scan found none.
    func xcodeBuildLine(xcode: XcodePresence = .system) -> FoundMoreSections.XcodeBuild? {
        guard ProjectsPageSwitch.ownedIDs.contains(FoundMoreSections.XcodeBuild.categoryID), xcode.isInstalled() else { return nil }
        let kept = foundTotals[Self.xcodeBuildKey].flatMap { $0.standing(at: folderClock()) == .stale ? nil : $0 }
        return .init(bytes: kept?.bytes, scanned: foundTotals[Screen.projects.rawValue] != nil)
    }

    /// Re-runs `recordFound` whenever a page's state changes, so the kept totals follow scans even while the sidebar is hidden.
    func trackFound() {
        withObservationTracking {
            for screen in Self.foundScreens { _ = pageFound(screen) }
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.recordFound()
                self?.trackFound()
            }
        }
    }

    /// A finished Leftovers scan: its tile keeps the size of what the list holds for a tick, also when something the sheet names keeps
    /// every tick off. Places left unread make it a floor; an installed app core could not identify may own some of it, so a ceiling. A scan
    /// that read no containers and found nothing keeps no zero, since most of what apps leave is in them.
    func recordLeftovers(_ found: FfiGoneApps, containers: Bool, at date: Date) {
        let bytes = found.apps.filter { $0.heldBy == nil }.reduce(UInt64(0)) { $0.saturatingAdd($1.sizeBytes) }
        if bytes == 0, !containers {
            leftoversListed = .needsAccess
            keepLeftovers(nil)
            return
        }
        leftoversListed = found.apps.isEmpty && found.unsure.isEmpty ? .nothing : .apps
        keepLeftovers(CleanLastScan(bytes: bytes, isLowerBound: !containers || !found.unreadPlaces.isEmpty, finishedAt: date,
                                    isUpperBound: bytes > 0 && !found.unidentifiedApps.isEmpty ? true : nil))
    }

    /// A move took its bytes off the total, whose scan keeps its date. An item core skipped belongs to an app that is back or was used, so
    /// the rest is a ceiling; with an unknown result the total is no longer true.
    func leftoversMoved(_ report: FfiUninstallReport?) {
        guard let kept = foundTotals[BoardApps.leftoversID] else { return }
        guard let report else {
            forgetLeftovers()
            return
        }
        let moved = report.bytesMovedToTrash, left = kept.bytes > moved ? kept.bytes - moved : 0
        keepLeftovers(CleanLastScan(bytes: left, isLowerBound: kept.isLowerBound, finishedAt: kept.finishedAt,
                                    isUpperBound: left > 0 && report.skippedCount > 0 ? true : kept.isUpperBound))
    }

    /// `Reset all settings`, and a move whose result is unknown.
    func forgetLeftovers() {
        leftoversListed = nil
        keepLeftovers(nil)
    }

    private func keepLeftovers(_ total: CleanLastScan?) {
        foundTotals[BoardApps.leftoversID] = total
        SidebarFoundStore.save(foundTotals, to: defaults)
    }

    /// Storage's free space with the word `free`: always known once the disk is read, so the row never goes blank.
    var sidebarFreeSpace: String? {
        guard let disk = storage.diskCapacity ?? machine?.disk, disk.totalBytes > 0 else { return nil }
        return SmartCleanBand.sidebarFigure(bytes: min(disk.availableBytes, disk.totalBytes), mark: .exact) + " free"
    }
}

extension BrowsersState {
    /// What the page's scan found to take or show, every profile's Space and Offline site data, whatever is ticked; a floor when a part
    /// could not be read in full or macOS kept a browser private. Nothing when the scan found none.
    var foundTotal: FoundTotal? {
        guard report != nil else { return nil }
        var bytes: UInt64 = 0
        var floor = hasLocked
        for profile in settledProfiles {
            for part in [profile.space.bytes, profile.offline.bytes].compactMap({ $0 }) {
                bytes = bytes.saturatingAdd(part.bytes)
                floor = floor || part.isFloor
            }
        }
        return bytes > 0 ? FoundTotal(bytes: bytes, mark: floor ? .atLeast : .exact) : nil
    }
}
