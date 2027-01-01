import Foundation
import TinyEngine

/// Storage's Applications table: its rows and order, the toolbar's `Uninstall…` and
/// `Update All (N)…`, a row's `Update`, and the names-first listing that fills sizes as they arrive while every other reader still sees
/// `.loading` then a list with every size (AC3).
@MainActor enum AppsTableTests {
    static func run() async throws {
        try rowsFollowTheDetails()
        try orderHoldsWhileSizesArrive()
        try uninstallFollowsThePick()
        try updateButtonsFollowTheUpdates()
        try lastUsedReadsAtOnce()
        try await namesFirstListingFillsSizes()
        print("PASS: 6 Applications table checks (rows from details, order while sizing, Uninstall… by pick, Update buttons, how long ago an app was used, names-first listing)")
    }

    private static func lastUsedReadsAtOnce() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 0, minute: 30))!
        func said(_ hours: Double) -> String { AppsTableModel.lastUsedTitle(now.addingTimeInterval(-hours * 3_600), now: now, calendar: calendar) }
        try check(said(0.25) == "Today" && said(-2) == "Today", "this day, or a clock that ran ahead")
        try check(said(1) == "Yesterday", "an hour ago, before midnight, was yesterday")
        try check(said(6 * 24) == "6 days ago" && said(30 * 24) == "30 days ago", "days within a month")
        try check(said(31 * 24) == "1 month ago" && said(95 * 24) == "3 months ago", "then months")
        try check(AppsTableCopy.lastUsed(now, loading: false)?.contains("2026") == true && AppsTableCopy.lastUsed(nil, loading: true) == nil
                  && AppsTableCopy.lastUsed(nil, loading: false) == "macOS has no last-used date for this app", "the date itself, or why there is none")
        try check(said(364 * 24) == "12 months ago" && said(365 * 24) == "1 year ago" && said(800 * 24) == "2 years ago", "then years")
    }

    private static func app(_ id: String, _ name: String, size: UInt64 = 0, blocked: String? = nil) -> FfiInstalledApp {
        FfiInstalledApp(appId: id, name: name, bundleId: nil, path: "/Applications/\(name).app", sizeBytes: size, lastUsedDays: nil,
                        blockedReason: blocked)
    }

    private static func rowsFollowTheDetails() throws {
        let listed = [app("a", "Zed"), app("b", "Arc"), app("c", "Mail")]
        let details = ["/Applications/Zed.app": FfiAppDetails(appId: "a", sizeBytes: 900, lastUsedAt: 86_400)]
        let kinds: [String: FfiAppKind] = ["/Applications/Zed.app": .universal, "/Applications/Arc.app": .appleSilicon]
        let update = CaskUpdate(id: "arc", name: "Arc", from: "1", to: "2", isRunning: false, appPath: "/Applications/Arc.app")
        let rows = AppsTableModel.rows(listed: listed, sizing: true, kinds: kinds, details: details, failed: ["/Applications/Mail.app"],
                                       running: ["/Applications/Arc.app"], updates: [update])
        try check(rows[0].size == 900 && rows[0].kind == .universal && rows[0].lastUsed == Date(timeIntervalSince1970: 86_400),
                  "a row with its details shows their size and date, and the kind read with the names")
        try check(rows[1].loading && rows[1].kind == .appleSilicon && rows[1].running && rows[1].update == update,
                  "an unread row is Calculating…, with its kind at once, running, with its update")
        try check(!rows[2].loading && rows[2].unread, "a failed read with no listed size reads —")
        try check(AppsTableModel.kindTitle(.appleSilicon) == "Apple Silicon" && AppsTableModel.kindTitle(.universal) == "Universal"
                  && AppsTableModel.kindTitle(.intel) == "Intel" && AppsTableModel.kindTitle(.other) == "Other"
                  && AppsTableModel.kindTitle(nil).isEmpty, "Finder's kind words")
        let loaded = AppsTableModel.rows(listed: [app("a", "Zed", size: 1_000)], sizing: false, kinds: [:], details: details, failed: [],
                                         running: [], updates: [])
        try check(loaded[0].size == 1_000, "a loaded list's size wins over an older detail (a refresh after an update)")
    }

    private static func orderHoldsWhileSizesArrive() throws {
        let listed = [app("a", "Zed", size: 30), app("b", "Arc", size: 10), app("c", "Mail", size: 20)]
        let rows = AppsTableModel.rows(listed: listed, sizing: false, kinds: [:], details: [:], failed: [], running: [], updates: [])
        func names(_ sort: AppsTableSort, query: String = "", sizing: Bool = false) -> [String] {
            AppsTableModel.ordered(rows, sort: sort, query: query, sizing: sizing).map(\.app.name)
        }
        try check(names(AppsTableSort(), sizing: true) == ["Arc", "Mail", "Zed"], "while sizes arrive the rows keep name order")
        try check(names(AppsTableSort()) == ["Zed", "Mail", "Arc"], "sizes in: largest first")
        try check(names(AppsTableSort().picking(.size)) == ["Arc", "Mail", "Zed"], "a second click on Size turns it round")
        try check(names(AppsTableSort(), query: "ma") == ["Mail"], "the filter keeps matches")
    }

    private static func uninstallFollowsThePick() throws {
        let rows = AppsTableModel.rows(listed: [app("a", "Arc"), app("s", "Safari", blocked: "system app"), app("c", "Cursor")], sizing: false,
                                       kinds: [:], details: [:], failed: [], running: ["/Applications/Arc.app"], updates: [])
        let none = AppsTableModel.uninstall(picked: nil, busy: false, wait: nil)
        try check(!none.enabled && !none.waits, "no pick: Uninstall… is off, explained by its tooltip only")
        let blocked = AppsTableModel.uninstall(picked: rows[1], busy: false, wait: nil)
        try check(!blocked.enabled && blocked.help == "system app", "a blocked app: off, with core's reason")
        let running = AppsTableModel.uninstall(picked: rows[0], busy: false, wait: nil)
        try check(running.enabled && running.quits && running.help == "Quit Arc before uninstalling", "a running app: the press quits it first")
        let refused = AppsTableModel.uninstall(picked: rows[0], busy: false, wait: nil, quitFailed: true)
        try check(refused.enabled && !refused.quits, "after a failed quit the same running app can be reviewed")
        let picked = AppsTableModel.uninstall(picked: rows[2], busy: false, wait: nil)
        try check(picked.enabled && !picked.quits, "a picked app that is not running: on (critical red), its press opens the review")
        try check(!AppsTableModel.uninstall(picked: rows[2], busy: true, wait: nil).enabled, "another action running: off")
        let measuring = AppsTableModel.uninstall(picked: rows[2], busy: false, wait: .measurement)
        try check(!measuring.enabled && measuring.waits && measuring.help == "Waiting for the disk measurement to finish",
                  "the disk measurement: off, and a press shows the toast")
    }

    private static func updateButtonsFollowTheUpdates() throws {
        let update = CaskUpdate(id: "arc", name: "Arc", from: "1", to: "2", isRunning: false, appPath: "/Applications/Arc.app")
        let rows = AppsTableModel.rows(listed: [app("a", "Arc"), app("c", "Cursor")], sizing: false, kinds: [:], details: [:], failed: [],
                                       running: [], updates: [update])
        try check(rows[0].update == update && rows[1].update == nil, "a row with an update has its Update button, others none")
        let row = AppsTableModel.rowUpdate(to: update.to, name: "Arc", busy: false, wait: nil)
        try check(row.enabled && row.help == "Update Arc to 2", "the row's Update names the new version")
        let none = AppsTableModel.updateAll(count: 0, checkFailed: false, checking: false, busy: false, wait: nil)
        try check(!none.enabled && none.help == "All apps are up to date" && AppsTableCopy.updateAll(0) == "Update All…",
                  "no update: Update All stays, off, with its reason")
        let some = AppsTableModel.updateAll(count: 3, checkFailed: false, checking: false, busy: false, wait: nil)
        try check(some.enabled && AppsTableCopy.updateAll(3) == "Update All (3)…", "updates: Update All (N)… is on")
        try check(AppsTableModel.updateAll(count: 3, checkFailed: false, checking: false, busy: false,
                                           wait: .measurement).waits, "the disk measurement holds Update All, and a press shows the toast")
    }

    private static func namesFirstListingFillsSizes() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-apps-table-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: InFlightMarker(directory: directory))
        let engine = NamesFirstEngine()
        let uninstall = UninstallState(engine: engine, actions: actions)
        await uninstall.listIfNeeded()?.value
        try check(uninstall.isWaitingToList, "Busy keeps the list waiting")
        let listing = uninstall.loadAutomatically(retryAfter: .milliseconds(1))
        let duplicate = uninstall.loadAutomatically(retryAfter: .milliseconds(1))
        // Bounded: a listing that fails or waits ends the loop and fails the check, never hangs the gate.
        for _ in 0..<10_000 where uninstall.sizing == nil {
            if case .failed = uninstall.listing { break }
            await Task.yield()
        }
        try check(uninstall.sizing != nil, "the names arrive (listing: \(uninstall.listing))")
        try check(uninstall.listing == .loading && !uninstall.isListing, "names in: others still see loading, core's gate is free")
        try check(uninstall.sizing?.map(\.name) == ["Arc", "Zed"], "the names show while sizes arrive")
        try check(uninstall.kinds["/Applications/Arc.app"] == .appleSilicon, "the kinds arrive with the names")
        await engine.release()
        try check(uninstall.listIfNeeded() == nil, "another automatic caller cannot replace rows while details arrive")
        await listing.value
        await duplicate.value
        let reads = await engine.nameReads
        try check(reads == 2, "one busy attempt and one successful retry across both callers")
        try check(uninstall.sizing == nil && uninstall.apps.map(\.sizeBytes) == [300, 100], "every size in: the list is loaded with them")
        try check(uninstall.details["/Applications/Arc.app"]?.lastUsedAt == 86_400, "details stay for the table, by path")
    }
}

/// Names at once; details wait for `release`.
private actor NamesFirstEngine: UninstallEngine {
    private var held: [CheckedContinuation<Void, Never>] = []
    private var open = false
    private(set) var nameReads = 0

    func release() {
        open = true
        for continuation in held { continuation.resume() }
        held = []
    }

    func uninstallListApps() async throws -> [FfiInstalledApp] { throw FfiError.Io(detail: "the table lists names first") }

    func uninstallListAppNames() async throws -> [FfiNamedApp] {
        nameReads += 1
        if nameReads == 1 { throw FfiError.Busy }
        return ["Arc", "Zed"].map {
            FfiNamedApp(app: FfiInstalledApp(appId: "id-\($0)", name: $0, bundleId: nil, path: "/Applications/\($0).app", sizeBytes: 0,
                                             lastUsedDays: nil, blockedReason: nil), kind: .appleSilicon)
        }
    }

    func uninstallAppDetails(_ appId: String) async throws -> FfiAppDetails {
        if !open { await withCheckedContinuation { held.append($0) } }
        return FfiAppDetails(appId: appId, sizeBytes: appId == "id-Arc" ? 300 : 100, lastUsedAt: 86_400)
    }

    func uninstallPreview(_ appId: String, byName: Bool, homebrew: Bool) async throws -> FfiUninstallPreview { throw FfiError.PreviewInvalid(detail: appId) }

    func uninstallExecute(_ previewId: String, itemIds: [String], token: CancellationToken,
                          progress: any ProgressListener) async throws -> FfiUninstallReport {
        throw FfiError.PreviewInvalid(detail: previewId)
    }
}
