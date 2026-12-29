#if TINY_SNAPSHOTS
import Foundation
import os
import TinyEngine

// Display data for the Browsers page's scenes (task 08), after the mock's own
// (`NORMAL`, `WORST`): Chrome's and Brave's figures are the owner's spike
// readings, Safari's, the accounts, the extension names and dates are illustration. Nothing is read from a browser, nothing is removed:
// the Clean engine answers a run with a report, the Browsers engine answers a privacy write with the counts it would take.
//
// Public API
//   BrowsersFixture.State                     which mock state the engines answer for
//   DisplayBrowsersEngine, DisplayBrowsersCleanEngine
//   DisplayBrowserTabSource                   the tab scenes' tabs and Automation answer; nothing reaches a browser (task 09)
//   BrowsersFixture.tabs(_:longTitles:)       the mock's `TABS`, repeated to a count
//   BrowsersFixture.processes()               a running Chrome's processes for the head's memory and CPU

enum BrowsersFixture {
    enum State: Equatable { case normal, running, perm, locked, empty, worst }

    struct Profile {
        let id: String
        let name: String
        var account: String?
        /// Megabytes: Cache, Code cache, Other, then Service Worker (offline site data).
        var space: [UInt64] = [0, 0, 0, 0]
        var trackers: UInt64 = 0, old: UInt64 = 0, kept: UInt64 = 0, history: UInt64 = 0
        var noHistory = false
        var extensions: [FfiBrowserExtension] = []
        var colour = true
    }

    struct Browser {
        let kind: FfiBrowserKind
        let name: String
        let bundleID: String
        var running = false
        var profiles: [Profile]
        /// Megabytes of the on-device AI model.
        var aiModel: UInt64 = 0
    }

    static let home = "/Users/you"
    static let mb: UInt64 = 1_000_000

    static func ext(_ name: String, _ mb: UInt64, _ flag: String = "", _ updated: (Int, Int)) -> FfiBrowserExtension {
        let letters = Array("abcdefghijklmnop")
        let id = String((name.unicodeScalars.map { letters[Int($0.value) % 16] } + Array(repeating: "a", count: 32)).prefix(32))
        return FfiBrowserExtension(id: id, name: name, version: "1.0", source: .installed, fromWebstore: true, disabled: flag == "off",
                                   stale: flag == "stale", installedAt: DisplayCleanEngine.day(2024, 1, 10),
                                   updatedAt: DisplayCleanEngine.day(updated.0, updated.1, 10), sizeBytes: mb * BrowsersFixture.mb, iconPath: nil)
    }

    static let p5 = [ext("1Password", 21, "", (2026, 11)), ext("React Developer Tools", 6, "", (2026, 10)), ext("JSON Formatter", 1, "stale", (2025, 6)),
                     ext("Google Docs Offline", 4, "off", (2026, 2))]
    static let p6 = [ext("uBlock Origin Lite", 3, "", (2026, 11)), ext("Grammarly", 38, "off", (2026, 9)), ext("Dark Reader", 2, "", (2026, 10)),
                     ext("Honey", 9, "stale", (2025, 2)), ext("Google Translate", 2, "", (2026, 8)), ext("Loom", 17, "", (2026, 11)),
                     ext("Momentum", 11, "stale", (2025, 1))]
    static let bw = [ext("Bitwarden", 14, "", (2026, 11)), ext("Vimium", 1, "", (2026, 7)), ext("MetaMask", 31, "", (2026, 11)),
                     ext("Wappalyzer", 7, "stale", (2025, 3)), ext("ColorZilla", 2, "off", (2026, 5)), ext("Tampermonkey", 3, "", (2026, 10))]

    static func browsers(_ state: State) -> [Browser] {
        var chrome = Browser(kind: .chrome, name: "Google Chrome", bundleID: "com.google.Chrome", profiles: [
            Profile(id: "Profile 5", name: "alex", account: "alex@example.com", space: [1100, 430, 290, 774], trackers: 492, kept: 4165,
                    extensions: p5),
            Profile(id: "Profile 6", name: "Personal", account: "personal@example.com", space: [3, 1, 0, 419], trackers: 57, old: 42, kept: 157,
                    history: 48, extensions: p6),
            Profile(id: "Profile 8", name: "Jordan", account: "jordan@company.example", space: [70, 27, 7, 46], kept: 110),
            Profile(id: "Profile 7", name: "Sam", account: "sam.family@example.com", trackers: 25, old: 60, history: 34,
                    extensions: [ext("Google Docs Offline", 4, "off", (2026, 2))]),
            Profile(id: "Profile 2", name: "Guest", space: [0, 0, 1, 0], old: 98, noHistory: true, colour: false),
        ])
        chrome.running = state == .running || state == .perm
        chrome.aiModel = 4_000
        let brave = Browser(kind: .brave, name: "Brave", bundleID: "com.brave.Browser", profiles: [
            Profile(id: "Default", name: "Work", space: [0, 0, 0, 5], trackers: 995, old: 77, kept: 426, history: 4905, extensions: bw)])
        let safari = Browser(kind: .safari, name: "Safari", bundleID: "com.apple.Safari", profiles: [Profile(id: "", name: "Safari", space: [240, 0, 70, 0])])
        guard state == .worst else { return [chrome, brave, safari] }
        let long = "Personal — shared with the design team for client reviews"
        for index in 0..<8 {
            let name = index == 0 ? long : "Test profile \(index + 2)"
            let step = UInt64(index)
            // The first profile holds 1 TB of cache, the worst a size column draws.
            let space: [UInt64] = [index == 0 ? 1_000_000 : step * 900 + 12, 5, 3, step * 2100]
            let trackers = UInt64(128_904 - index * 9000)
            let extensions: [FfiBrowserExtension] = index == 0 ? p6 + bw : []
            chrome.profiles.append(Profile(id: "Profile \(10 + index)", name: name,
                                           account: index == 0 ? "a.very.long.email.address.for.testing.truncation@company-name.example.com" : nil, space: space, trackers: trackers, old: 41_022, kept: 2,
                                           history: 99_999, extensions: extensions, colour: index % 3 != 2))
        }
        return [chrome, brave, safari,
                Browser(kind: .arc, name: "Arc", bundleID: "company.thebrowser.Browser", running: true, profiles: [Profile(id: "Default", name: "Arc")]),
                Browser(kind: .edge, name: "Microsoft Edge", bundleID: "com.microsoft.edgemac", profiles: [
                    Profile(id: "Default", name: "Default", space: [12000, 3100, 40, 8800], trackers: 3, old: 1, kept: 1)]),
                Browser(kind: .firefox, name: "Firefox", bundleID: "org.mozilla.firefox", profiles: [
                    Profile(id: "abcd1234.default-release", name: "default-release", space: [600, 0, 0, 0], trackers: 40, old: 12, kept: 300,
                            history: 1200)])]
    }

    static func report(_ state: State, generation: UInt64 = 1) -> FfiBrowsersReport {
        FfiBrowsersReport(generation: generation, browsers: browsers(state).map { browser in
            FfiBrowser(kind: browser.kind, name: browser.name, bundleId: browser.bundleID, running: browser.running, profiles: (state == .locked && browser.kind != .safari ? [] : browser.profiles).map { profile in
                let safari = browser.kind == .safari
                let denied = safari && (state == .perm || state == .locked)
                let privacy = FfiProfilePrivacy(
                    supported: !safari, issue: safari ? FfiBrowserIssue(kind: denied ? .permissionDenied : .notSupported, path: nil, detail: "fixture") : nil,
                    trackers: state == .empty ? 0 : profile.trackers, old: state == .empty ? 0 : profile.old, kept: profile.kept + (state == .empty ? profile.trackers : 0),
                    trackerSites: profile.trackers / 4, oldSites: profile.old / 4, oldHistoryEntries: state == .empty ? 0 : profile.history,
                    historyIsEmpty: profile.noHistory)
                return FfiBrowserProfile(id: profile.id, name: profile.name, userName: profile.account,
                                         avatar: FfiProfileAvatar(iconIndex: 26, usesAccountPicture: false, accountPicture: nil),
                                         highlightColor: profile.colour && !safari ? 0xFF4A_6FA5 : nil,
                                         space: state == .empty ? FfiProfileSpace(cacheBytes: 0, codeCacheBytes: 0, otherBytes: 0, offlineBytes: 0)
                                             : FfiProfileSpace(cacheBytes: profile.space[0] * mb, codeCacheBytes: profile.space[1] * mb,
                                                               otherBytes: profile.space[2] * mb, offlineBytes: profile.space[3] * mb),
                                         privacy: privacy, extensions: profile.extensions,
                                         extensionsIssue: nil)
            }, aiModelBytes: state == .locked ? 0 : browser.aiModel * mb,
               issue: state == .locked && browser.kind != .safari ? FfiBrowserIssue(kind: .permissionDenied, path: nil, detail: "fixture") : nil)
        })
    }

    /// The two Clean categories, each profile's folders filed under it as core files them. A running browser's folders are left out,
    /// as core's provider leaves them out; in `perm` Safari's are unread.
    static func categories(_ state: State) -> [FfiCleanCategory] {
        guard state != .empty, state != .locked else { return [] }
        var caches: [FfiCleanCandidate] = [], offline: [FfiCleanCandidate] = []
        for browser in browsers(state) where !browser.running && !(browser.kind == .safari && state == .perm) {
            for profile in browser.profiles {
                let evidence = [FfiEvidence.browserProfile(browser: browser.name, kind: browser.kind, profileId: profile.id, profileName: profile.name)]
                let root = "\(home)/Library/Caches/\(browser.name)/\(profile.id)"
                for (index, folder) in ["Cache", "Code Cache", "Storage"].enumerated() where profile.space[index] > 0 {
                    caches.append(DisplayCleanEngine.item("\(browser.kind)-\(profile.id)-\(index)", "\(root)/\(folder)", profile.space[index] * mb, .review, evidence))
                }
                if profile.space[3] > 0 {
                    offline.append(DisplayCleanEngine.item("\(browser.kind)-\(profile.id)-sw", "\(home)/Library/Application Support/\(browser.name)/\(profile.id)/Service Worker/CacheStorage",
                                                           profile.space[3] * mb, .review, evidence))
                }
            }
        }
        return [DisplayCleanEngine.category("browser-caches", "Browser caches", "fixture", .review, .appRecreates, caches),
                DisplayCleanEngine.category("browser-offline-data", "Offline site data", "fixture", .review, .trashOnly, offline)]
    }
}

extension BrowsersFixture {
    /// The mock's `TABS` (illustration), repeated to `count`; `longTitles` makes the first two the worst case's long titles.
    static func tabs(_ count: Int, longTitles: Bool = false) -> [BrowserTab] {
        let titles: [(String, String)] = [("YouTube", "https://www.youtube.com/"), ("Home / X", "https://x.com/home"),
                                          ("Google Translate", "https://translate.google.com/"),
                                          ("Pull request #57 · mxrsv/tinysift", "https://github.com/mxrsv/tinysift/pull/57"),
                                          ("Inbox (3) · Gmail", "https://mail.google.com/mail/u/0/"), ("Dashboard · Acme", "https://example.com/"),
                                          ("Notion – Roadmap", "https://www.notion.so/roadmap"), ("Figma – Browsers page", "https://www.figma.com/file/x")]
        return (0..<count).map { index in
            let (title, url) = titles[index % titles.count]
            let long = longTitles && index < 2
            return BrowserTab(address: .id(String(1000 + index)),
                              title: long ? "A very long page title that keeps going past the edge of the row, and then some more words — \(title)" : title,
                              url: long && index == 1 ? "https://a-very-long-subdomain-name.of-a-site-with-a-long-host.example.com/path" : url)
        }
    }

    /// A running Chrome: the app and two helpers, 1.8 GB and 48% of one core (6% of an 8-core Mac), as the mock's head reads.
    static func processes() -> FfiProcessSnapshot {
        let app = "/Applications/Google Chrome.app"
        let helper = "\(app)/Contents/Frameworks/Google Chrome Framework.framework/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Helper"
        let rows = [(1, "\(app)/Contents/MacOS/Google Chrome", Float(30), UInt64(900_000_000)), (2, helper, 12, 600_000_000),
                    (3, helper, 6, 300_000_000)].map { pid, path, cpu, memory in
            FfiProcessInfo(pid: UInt32(95_000 + pid), name: "Google Chrome", user: NSUserName(), isCurrentUser: true,
                           parentPid: pid == 1 ? nil : 95_001, startTime: 10, cpuPercent: cpu, cpuMeasured: true, memoryBytes: memory,
                           executablePath: path, refusal: nil)
        }
        return FfiProcessSnapshot(processes: rows, sampledAt: UInt64(Date().timeIntervalSince1970), cpuMeasured: true,
                                  systemUsage: FfiSystemUsage(cpuPercent: 12, cpuWarmingUp: false, memoryUsedBytes: 9_000_000_000,
                                                              memoryTotalBytes: 16_000_000_000, memoryAppsBytes: nil, memoryWiredBytes: nil,
                                                              memoryCompressedBytes: nil, cpuCores: [], cpuBrand: nil, logicalCores: 8,
                                                              loadAverage: nil, swapUsedBytes: nil, swapTotalBytes: nil, memoryPressure: nil))
    }
}

/// The tab scenes' source: one Automation answer and one list for every browser, a close that always closes, an Undo that opens
/// nothing. `fails` answers a read as a browser that did not answer in time.
struct DisplayBrowserTabSource: BrowserTabSource {
    let access: BrowserTabsAccess
    private let list: OSAllocatedUnfairLock<[BrowserTab]>
    var fails = false

    init(access: BrowserTabsAccess, list: [BrowserTab], fails: Bool = false) {
        self.access = access
        self.list = OSAllocatedUnfairLock(initialState: list)
        self.fails = fails
    }

    func access(bundleID: String) async -> BrowserTabsAccess { access }
    func requestAccess(bundleID: String) async -> BrowserTabsAccess { access }

    func tabs(kind: FfiBrowserKind, bundleID: String) async throws -> [BrowserTab] {
        if fails { throw BrowserTabsError.timedOut }
        return list.withLock { $0 }
    }

    /// Display only: the tab leaves this list, no browser is told.
    func close(_ tab: BrowserTab, kind: FfiBrowserKind, bundleID: String) async throws -> Bool {
        list.withLock { $0.removeAll { $0.address == tab.address } }
        return true
    }
    func reopen(_ url: String, bundleID: String) async throws {}
}

/// The Browsers scan as the scenes see it. `stalls`: the scan waits until it is cancelled (the scanning scene's second scan).
struct DisplayBrowsersEngine: BrowsersEngine {
    /// How the hub scenes' scan goes: as the fixture's, waiting on a named browser with
    /// no report yet, finding no browser, or failing with a message.
    enum Scan: Equatable { case fixture, reads(String), none, fails(String) }

    let state: BrowsersFixture.State
    var stallsAfterFirst = false
    var scan = Scan.fixture
    /// What discovery lists for the hub; nil lists the fixture's browsers.
    var found: [FfiDiscoveredBrowser]?
    private let scans = OSAllocatedUnfairLock(initialState: 0)

    init(state: BrowsersFixture.State, stallsAfterFirst: Bool = false, scan: Scan = .fixture, found: [FfiDiscoveredBrowser]? = nil) {
        self.state = state
        self.stallsAfterFirst = stallsAfterFirst
        self.scan = scan
        self.found = found
    }

    func browsersScan(token: CancellationToken, progress: any ProgressListener) async throws -> FfiBrowsersReport {
        let count = scans.withLock { value -> Int in value += 1; return value }
        if stallsAfterFirst, count > 1 {
            progress.onProgress(progress: FfiProgress(operation: "browsers", completed: 5, total: 7, message: "Brave"))
            while !token.isCancelled() { try await Task.sleep(for: .milliseconds(50)) }
            throw FfiError.Cancelled
        }
        switch scan {
        case .fixture: break
        case .reads(let browser):
            progress.onProgress(progress: FfiProgress(operation: "browsers", completed: 1, total: 7, message: browser))
            while !token.isCancelled() { try await Task.sleep(for: .milliseconds(50)) }
            throw FfiError.Cancelled
        case .none: return FfiBrowsersReport(generation: UInt64(count), browsers: [])
        case .fails(let message): throw FfiError.Unsupported(detail: message)
        }
        return BrowsersFixture.report(state, generation: UInt64(count))
    }

    func browsersDiscover() async throws -> [FfiDiscoveredBrowser] {
        found ?? BrowsersFixture.browsers(state).map { FfiDiscoveredBrowser(kind: $0.kind, name: $0.name, bundleId: $0.bundleID) }
    }

    /// Display only: a privacy write is answered with the counts it would take, and nothing is written.
    func cleanBrowserPrivacy(generation: UInt64, kind: FfiBrowserKind, profileID: String) async throws -> BrowserPrivacyRun {
        let profile = BrowsersFixture.browsers(state).first { $0.kind == kind }?.profiles.first { $0.id == profileID }
        return BrowserPrivacyRun(undoID: "undo-\(profileID)", cookies: (profile?.trackers ?? 0) + (profile?.old ?? 0), historyEntries: profile?.history ?? 0)
    }

    func undoBrowserPrivacy(kind: FfiBrowserKind, profileID: String, undoID: String) async throws {}
}

/// The two Clean categories for the scenes; a run is answered with every item removed, and nothing is.
struct DisplayBrowsersCleanEngine: CleanEngine {
    let state: BrowsersFixture.State
    var stallsAfterFirst = false
    private let scans = OSAllocatedUnfairLock(initialState: 0)
    private let preview = OSAllocatedUnfairLock<FfiPreview?>(initialState: nil)

    init(state: BrowsersFixture.State, stallsAfterFirst: Bool = false) {
        self.state = state
        self.stallsAfterFirst = stallsAfterFirst
    }

    func cleanDiscover(_ options: FfiCleanOptions, token: CancellationToken, progress: any ProgressListener) async throws -> FfiDiscovery {
        let count = scans.withLock { value -> Int in value += 1; return value }
        if stallsAfterFirst, count > 1 {
            while !token.isCancelled() { try await Task.sleep(for: .milliseconds(50)) }
            throw FfiError.Cancelled
        }
        return FfiDiscovery(discoveryId: "browsers", categories: BrowsersFixture.categories(state))
    }

    func cleanPreview(_ candidateIds: [String], mode: FfiDeleteMode) async throws -> FfiPreview {
        let categories = BrowsersFixture.categories(state)
        let items = categories.flatMap { category in
            category.candidates.filter { candidateIds.contains($0.id) }.map {
                FfiPreviewItem(candidateId: $0.id, categoryId: category.id, path: $0.path, sizeBytes: $0.sizeBytes, risk: $0.risk, covers: [],
                               permanent: CleanState.isPermanent(category, mode: mode), needsAdmin: false)
            }
        }
        let freed = items.filter(\.permanent).reduce(0) { $0 + $1.sizeBytes }
        let built = FfiPreview(previewId: "browsers", items: items, excluded: [], bytesSelected: items.reduce(0) { $0 + $1.sizeBytes },
                               expiresInSeconds: 900, bytesToFree: freed, bytesToFreeIsUpperBound: false,
                               bytesToTrash: items.reduce(0) { $0 + $1.sizeBytes } - freed, bytesRequested: 0, bytesNeedingAdmin: 0)
        preview.withLock { $0 = built }
        return built
    }

    func cleanProtection() async throws -> FfiProtection {
        FixtureProtection(rules: []).reading(candidates: BrowsersFixture.categories(state).flatMap(\.candidates), discoveryId: "browsers",
                                             location: "Display only")
    }

    func cleanKeep(_ candidateId: String, expectedRevision: UInt64) async throws -> FfiProtection {
        throw FfiError.Unsupported(detail: "the snapshot engine never saves kept paths")
    }

    func cleanUnkeep(_ ruleId: String, expectedRevision: UInt64) async throws -> FfiProtection {
        throw FfiError.Unsupported(detail: "the snapshot engine never removes kept paths")
    }

    func cleanRemove(_ previewId: String, token: CancellationToken, progress: any ProgressListener) async throws -> FfiRemovalReport {
        let items = preview.withLock { $0 }?.items ?? []
        let results = items.map {
            FfiRemovalResult(candidateId: $0.candidateId, categoryId: $0.categoryId, path: $0.path, sizeBytes: $0.sizeBytes,
                             outcome: $0.permanent ? .deleted : .movedToTrash)
        }
        let freed = items.filter(\.permanent).reduce(0) { $0 + $1.sizeBytes }
        let moved = items.filter { !$0.permanent }.reduce(0) { $0 + $1.sizeBytes }
        return FfiRemovalReport(results: results, bytesSelected: freed + moved, bytesFreed: freed, bytesFreedIsUpperBound: false,
                                bytesMovedToTrash: moved, deletedCount: UInt64(items.filter(\.permanent).count),
                                movedCount: UInt64(items.filter { !$0.permanent }.count), failedCount: 0, skippedCount: 0, notAttemptedCount: 0,
                                stopped: nil, bytesRequested: 0, authenticationCancelled: false)
    }
}
#endif
