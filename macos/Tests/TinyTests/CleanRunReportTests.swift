import Foundation
import TinyEngine

/// The honest done view and the run report against the fake engine (FG2, FG3, RM2, RM4;
/// AC-H4 app half, AC-H6, AC-H9, AC-H15): measured freed, the Trash apart with a red Empty Trash, failures by cause with one action and
/// no raw error, the free-space sentence only below half, one JSON file per run in the check's own folder, the newest 20 kept.
@MainActor enum CleanRunReportTests {
    private typealias T = CleanTests
    private static let gigabyte: UInt64 = 1_000_000_000

    static func run() async throws {
        try await aRunWritesOneReportWithEveryField()
        try theStoreKeepsTwentyAndTouchesNothingElse()
        try failuresGroupByCauseWithOneActionAndNoRawText()
        try anItemBoundForTheTrashNeverGetsADeleteCommand()
        try await theDoneViewShowsFreedTrashAndCausesApart()
        try theHoldsSpaceSentenceAppearsOnlyBelowHalf()
        try await emptyTrashConfirmsInRed()
        try releaseRowsSayPartlyRemovedAndTheCause()
        print("PASS: 8 run report and done checks (one report per run with every field and three free-space readings, 20 kept and nothing else touched, causes with one action and no raw text, no delete command for an item bound for the Trash, freed, Trash and causes apart, the half threshold, Empty Trash in red, release rows say Partly removed)")
    }

    // MARK: Fixtures

    private static func categories() -> [FfiCleanCategory] {
        [
            T.category("user-caches", candidates: [T.candidate("u1", size: 4 * gigabyte, path: "/u/c/one"),
                                                   T.candidate("u2", size: 3 * gigabyte, path: "/u/c/two")]),
            T.category("cargo", candidates: [T.candidate("k1", size: 2 * gigabyte, path: "/u/cargo")]),
            T.category("downloads-old", risk: .review, candidates: [T.candidate("d1", risk: .review, size: 1 * gigabyte, path: "/u/dl")],
                       comesBack: .trashOnly),
            T.category("trash", risk: .destructive, desktop: .emptyTrash, candidates: [T.candidate("t1", size: 5 * gigabyte, path: "/u/.Trash", evidence: [.trashEntry(name: "a.mov", bytes: 1_000, addedAt: 1)])],
                       comesBack: .notRecoverable),
        ]
    }

    private static func result(_ id: String, _ category: String, _ size: UInt64, _ outcome: FfiRemovalOutcome, extent: FfiRemovalExtent,
                               freed: UInt64 = 0, left: UInt64 = 0, cause: FfiFailureCause? = nil, raw: String? = nil) -> FfiRemovalResult {
        FfiRemovalResult(candidateId: id, categoryId: category, path: "/u/\(id)", sizeBytes: size, outcome: outcome, extent: extent,
                         bytesFreed: freed, bytesLeft: left, cause: cause, rawError: raw)
    }

    /// u1 deleted (measured 3.5 GB of its 4), u2 partly removed (1 GB freed, 2 GB left, no permission), k1 in use, d1 to the Trash.
    private static let answer: [FfiRemovalResult] = [
        result("u1", "user-caches", 4 * gigabyte, .deleted, extent: .removed, freed: 3_500_000_000),
        result("u2", "user-caches", 3 * gigabyte, .failed(reason: .deleteFailed, detail: "Operation not permitted (os error 1)", sourceStillPresent: true),
               extent: .partlyRemoved, freed: 1 * gigabyte, left: 2 * gigabyte, cause: .noPermission, raw: "Operation not permitted (os error 1)"),
        result("k1", "cargo", 2 * gigabyte, .skipped(reason: .appRunning, detail: "cargo"), extent: .notRemoved, cause: .inUse,
               raw: "cargo is running"),
        result("d1", "downloads-old", 1 * gigabyte, .movedToTrash, extent: .movedToTrash),
    ]

    private static func report(_ results: [FfiRemovalResult]) -> FfiRemovalReport {
        var report = T.removal(results.map(\.outcome))
        report.results = results
        report.bytesFreed = results.reduce(0) { $0 + $1.bytesFreed }
        report.bytesMovedToTrash = results.filter { $0.extent == .movedToTrash }.reduce(0) { $0 + $1.sizeBytes }
        report.bytesLeft = results.reduce(0) { $0 + $1.bytesLeft }
        return report
    }

    /// Scans, ticks `ids`, confirms and lets the engine answer `results`. Returns the confirmed preview.
    @discardableResult
    private static func run(_ clean: CleanState, _ engine: FakeCleanEngine, ids: Set<String>, answering results: [FfiRemovalResult]) async throws -> FfiPreview {
        clean.setTicks(in: Set(clean.categories.map(\.id)), to: ids)
        await clean.requestPreview()?.value
        guard let preview = clean.preview, clean.requestMove() != nil else { throw CheckFailure(message: "preview and confirmation") }
        await engine.answerRemoval(with: report(results))
        await clean.finishConfirmation(true, previewId: preview.previewId)?.value
        return preview
    }

    // MARK: Checks

    /// AC-H6: one file per run, named by its start time, with the confirmed figure, every item's fields and the free-space readings
    /// (before, right after, and the later one), in the check's own folder.
    private static func aRunWritesOneReportWithEveryField() async throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let (clean, engine, _, cleanup) = T.make(now: { start })
        defer { cleanup() }
        var readings: [Int64] = [100 * Int64(gigabyte), 102 * Int64(gigabyte), 104 * Int64(gigabyte)]
        clean.runRecorder.readFreeSpace = { readings.isEmpty ? nil : readings.removeFirst() }
        await engine.useCategories(categories())
        await clean.scan()?.value
        let preview = try await run(clean, engine, ids: ["u1", "u2", "k1", "d1"], answering: answer)
        await clean.runRecorder.settled()
        guard let store = clean.runRecorder.store else { throw CheckFailure(message: "no store") }
        try check(store.directory.path.hasPrefix(FileManager.default.temporaryDirectory.path) && store != CleanRunReportStore.standard(),
                  "checks write into their own temporary folder, never Application Support")
        // A process with no bundle ID, as these checks are, has no app folder: it once wrote its disk samples into the release app's.
        try check(CleanRunReportStore.standard(bundleID: nil) == nil && CleanRunReportStore.standard(bundleID: "com.example.app") != nil,
                  "no bundle ID, no store")
        try check(store.names() == [CleanRunReportStore.name(for: start)], "one file per run, named by its start time: \(store.names())")
        let written = try store.read(store.names()[0])
        try check(written.confirmedFreeBytes == preview.bytesToFree && written.confirmedTrashBytes == preview.bytesToTrash
                  && written.startedAt == start && written.finishedAt == start, "the figure at confirmation and the times")
        try check(written.bytesFreed == 4_500_000_000 && written.bytesMovedToTrash == gigabyte && written.bytesLeft == 2 * gigabyte, "the run's measured totals")
        let partly = written.items.first { $0.path == "/u/u2" }
        try check(written.items.count == 4 && partly?.category == "user-caches" && partly?.plannedBytes == 3 * gigabyte && partly?.freedBytes == gigabyte
                  && partly?.leftBytes == 2 * gigabyte && partly?.extent == "partlyRemoved" && partly?.cause == "noPermission"
                  && partly?.outcome == "failed: deleteFailed" && partly?.rawError == "Operation not permitted (os error 1)",
                  "per item: category, path, planned, measured freed, outcome, extent, cause and the raw error: \(String(describing: partly))")
        try check(written.freeSpace.map(\.freeBytes) == [100, 102, 104].map { $0 * Int64(gigabyte) } && written.freeRise == 4 * Int64(gigabyte),
                  "three free-space readings; the larger rise is kept: \(written.freeSpace)")
        // k1 was skipped, so it can be cleaned again in the same second.
        try await run(clean, engine, ids: ["k1"], answering: [result("k1", "cargo", 2 * gigabyte, .deleted, extent: .removed, freed: 2 * gigabyte)])
        try check(store.names().count == 2 && store.names()[1].hasSuffix("-2.json"), "a second run in the same second gets its own file: \(store.names())")
    }

    private static func theStoreKeepsTwentyAndTouchesNothingElse() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-run-reports-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = CleanRunReportStore(directory: directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let other = directory.appendingPathComponent("notes.txt")
        try Data("mine".utf8).write(to: other)
        let preview = FfiPreview(previewId: "p", items: [], excluded: [], bytesSelected: 0, expiresInSeconds: 60, bytesToFree: 0,
                                 bytesToFreeIsUpperBound: false, bytesToTrash: 0, bytesRequested: 0, bytesNeedingAdmin: 0)
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        for minute in 0..<22 { try store.write(CleanRunReport(preview: preview, startedAt: base.addingTimeInterval(Double(minute) * 60))) }
        let names = store.names()
        try check(names.count == CleanRunReportStore.kept && names.first == CleanRunReportStore.name(for: base.addingTimeInterval(120))
                  && names.last == CleanRunReportStore.name(for: base.addingTimeInterval(21 * 60)), "the newest 20 stay: \(names.first ?? "")")
        try check(FileManager.default.fileExists(atPath: other.path), "a file the store did not write is never touched")
        // An old report that cannot be removed fails the prune only: the new report is written once and its name returned, so the
        // later free-space reading rewrites it instead of writing the run again as "-2".
        let stuck = directory.appendingPathComponent(CleanRunReportStore.name(for: base.addingTimeInterval(-60)))
        let locked = stuck.appendingPathComponent("locked")
        try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: locked.appendingPathComponent("held"))
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: locked.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: locked.path) }
        let later = CleanRunReport(preview: preview, startedAt: base.addingTimeInterval(30 * 60))
        let written = try store.write(later)
        try check(written == CleanRunReportStore.name(for: later.startedAt) && FileManager.default.fileExists(atPath: stuck.path),
                  "a failed prune never fails the write: \(written)")
        let rewritten = try store.write(later, as: written)
        try check(rewritten == written && !store.names().contains { $0.hasSuffix("-2.json") }, "the rewrite keeps its name")
    }

    /// AC-H4 (app half): each cause has its sentence, size and one action; Automation-denied Empty Trash goes to Automation, not Full
    /// Disk Access; nothing on screen carries core's raw error.
    private static func failuresGroupByCauseWithOneActionAndNoRawText() throws {
        let raw = "RAW-ERROR-TEXT"
        let results: [FfiRemovalResult] = [
            result("a", "user-caches", 10, .failed(reason: .deleteFailed, detail: raw, sourceStillPresent: true), extent: .notRemoved, left: 10, cause: .noPermission, raw: raw),
            result("t1", "trash", 50, .failed(reason: .automationDenied, detail: raw, sourceStillPresent: true), extent: .notRemoved, left: 50, cause: .noPermission, raw: raw),
            result("b", "cargo", 20, .skipped(reason: .appRunning, detail: "cargo"), extent: .notRemoved, cause: .inUse, raw: raw),
            result("c", "user-caches", 30, .failed(reason: .deleteFailed, detail: raw, sourceStillPresent: true), extent: .notRemoved, left: 30, cause: .needsAdministrator, raw: raw),
            result("d", "user-caches", 40, .failed(reason: .deleteFailed, detail: raw, sourceStillPresent: true), extent: .partlyRemoved, freed: 5, left: 35, cause: .protectedByMacos, raw: raw),
            result("e", "user-caches", 60, .skipped(reason: .changed, detail: raw), extent: .notRemoved, cause: .changedSinceScan, raw: raw),
            result("f", "user-caches", 70, .skipped(reason: .missing, detail: nil), extent: .notRemoved, cause: .alreadyGone),
            result("g", "user-caches", 80, .failed(reason: .toolFailed, detail: raw, sourceStillPresent: true), extent: .notRemoved, left: 80, cause: .other, raw: raw),
            result("h", "user-caches", 90, .notAttempted, extent: .notRemoved),
            result("i", "user-logs", 15, .failed(reason: .trashFailed, detail: raw, sourceStillPresent: true), extent: .notRemoved, left: 15, cause: .diskFull, raw: raw),
        ]
        let groups = CleanFailureGroup.groups(report(results), trashRows: ["t1"])
        let byKind = Dictionary(uniqueKeysWithValues: groups.map { ($0.kind, $0) })
        try check(groups.count == 9 && byKind.keys.count == 9, "one group per cause; a run's Stop leaves none: \(groups.map(\.kind))")
        try check(byKind[.noPermission]?.action == .allowAccess && byKind[.automation]?.action == .automationSettings
                  && byKind[.inUse]?.action == .scanAgain && byKind[.changedSinceScan]?.action == .scanAgain
                  && byKind[.needsAdministrator]?.action == .copyCommand("sudo rm -rf '/u/c'")
                  && byKind[.protectedByMacos]?.action == .reveal("/u/d") && byKind[.other]?.action == .reveal("/u/g")
                  && byKind[.alreadyGone]?.action == nil, "one action per cause")
        try check(byKind[.diskFull]?.sentence.contains("the disk is full") == true && byKind[.diskFull]?.action == .scanAgain, "a full disk is named, not `couldn’t be removed`")
        try check(byKind[.automation]?.bytes == 50 && byKind[.noPermission]?.bytes == 10, "the denied Empty Trash is Automation's, not Full Disk Access's")
        let coreSaysAutomation = result("t2", "trash", 7, .failed(reason: .automationDenied, detail: raw, sourceStillPresent: true),
                                        extent: .notRemoved, left: 7, cause: .automationDenied, raw: raw)
        try check(CleanFailureGroup.kind(of: coreSaysAutomation, trashRows: []) == .automation,
                  "core's own AutomationDenied cause goes to Automation even outside the Trash row")
        try check(byKind[.protectedByMacos]?.bytes == 35 && byKind[.inUse]?.bytes == 20, "a failure counts what is left, a skip its scan size")
        try check(groups.allSatisfy { !$0.sentence.contains(raw) && $0.sentence.contains(CleanCopy.bytes($0.bytes)) },
                  "each sentence has its size and never the raw error")
        try check(groups.map(\.bytes) == groups.map(\.bytes).sorted(by: >), "largest first")
        // A held file is the same cause, but its holder may be a shell or a helper: nothing then says that quitting an app frees it.
        let held = result("p", "user-caches", 25, .skipped(reason: .heldByProcess, detail: "zsh"), extent: .notRemoved, cause: .inUse)
        let withProcess = CleanFailureGroup.groups(report(results + [held]), trashRows: ["t1"]).first { $0.kind == .inUse }
        try check(byKind[.inUse]?.heldByProcess == false && byKind[.inUse]?.sentence.contains("in use by an open app") == true,
                  "an item whose own app runs keeps its sentence")
        try check(withProcess?.heldByProcess == true && withProcess?.bytes == 45 && withProcess?.count == 2 && withProcess?.action == .scanAgain
                  && withProcess?.sentence == "\(CleanCopy.bytes(45)) is in use. Quit the app or end the process using it, then scan again.",
                  "a group with a process-held item names no open app: \(String(describing: withProcess?.sentence))")
        try check(groups.allSatisfy { $0.kind == .inUse || !$0.heldByProcess }, "only the in-use group carries the mark")
        try check(CleanCopy.causeLine(held, trashRows: []) == "In use by a running process. Scan again once it has ended.",
                  "a process-held row's line: \(String(describing: CleanCopy.causeLine(held, trashRows: [])))")
        try check(CleanCopy.outcome(held.outcome) == "Skipped: a running process is using it (zsh)", "the outcome names the process: \(CleanCopy.outcome(held.outcome))")
        let model = CleanDoneModel(freedBytes: 1, failures: groups)
        try check(model.couldntBytes == 10 + 50 + 20 + 30 + 35 + 60 + 80 + 15, "already gone is counted, not a failure")
    }

    /// A move to the Trash that another owner refused must not be answered with `sudo rm -rf`: the person agreed to a move they
    /// can take back, and the command deletes for good. Only a refused permanent delete offers the command, for exactly its own
    /// paths, and its sentence says what the command does. The Trash row (its path is the Trash folder), a tool's failure and a
    /// skip are fabricated here though core reports none of them with this cause today: they must stay without a command too.
    private static func anItemBoundForTheTrashNeverGetsADeleteCommand() throws {
        let raw = "RAW-ERROR-TEXT"
        func refused(_ id: String, _ category: String, _ size: UInt64, _ outcome: FfiRemovalOutcome, extent: FfiRemovalExtent = .notRemoved,
                     freed: UInt64 = 0) -> FfiRemovalResult {
            result(id, category, size, outcome, extent: extent, freed: freed, left: size - freed, cause: .needsAdministrator, raw: raw)
        }
        func failed(_ reason: FfiRemovalFailure) -> FfiRemovalOutcome { .failed(reason: reason, detail: raw, sourceStillPresent: true) }
        let results = [
            refused("mine", "downloads-old", 40, failed(.trashFailed)),
            refused("cache", "user-caches", 30, failed(.deleteFailed)),
            refused("half", "user-caches", 25, failed(.deleteFailed), extent: .partlyRemoved, freed: 5),
            refused("t1", "trash", 20, failed(.trashFailed)),
            refused("tool", "cargo", 10, failed(.toolFailed)),
            refused("skip", "user-caches", 5, .skipped(reason: .changed, detail: raw)),
        ]
        let groups = CleanFailureGroup.groups(report(results), trashRows: ["t1"])
        let commands = groups.compactMap { group -> String? in
            if case .copyCommand(let command)? = group.action { return command }
            return nil
        }
        try check(commands == ["sudo rm -rf '/u/cache' '/u/half'"], "one command, naming only what the run was deleting for good: \(commands)")
        let deleted = groups.first { $0.kind == .needsAdministrator }
        try check(deleted?.bytes == 30 + 20 && deleted?.sentence == "\(CleanCopy.bytes(50)) needs an administrator. The command deletes it for good: paste it in Terminal, then scan again.",
                  "the command's sentence says it deletes for good: \(deleted?.sentence ?? "none")")
        let left = groups.first { $0.kind == .leftForAdministrator }
        try check(left?.paths == ["/u/mine", "/u/t1", "/u/tool", "/u/skip"] && left?.bytes == 40 + 20 + 10 + 5 && left?.action == .reveal("/u/mine"),
                  "everything else another owner holds is one group, shown in Finder: \(String(describing: left))")
        try check(left?.sentence == "\(CleanCopy.bytes(75)) stays where it is. Only an administrator can move it.",
                  "its sentence says the item stayed and names no command: \(left?.sentence ?? "none")")
        try check(groups.count == 2 && groups.allSatisfy { !$0.sentence.contains(raw) }, "two groups, neither with the raw error")
        try check(CleanCopy.causeLine(results[0], trashRows: ["t1"]) == "Only an administrator can move it."
                  && CleanCopy.causeLine(results[1], trashRows: ["t1"]) == "Needs an administrator."
                  && CleanCopy.causeLine(results[2], trashRows: ["t1"]) == "Partly removed: \(CleanCopy.bytes(5)) freed, \(CleanCopy.bytes(20)) left. Needs an administrator.",
                  "the row lines tell the two apart")
    }

    /// AC-H9 with the fake engine: measured freed, the Trash apart, two failure groups.
    private static func theDoneViewShowsFreedTrashAndCausesApart() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories(categories())
        await clean.scan()?.value
        try await run(clean, engine, ids: ["u1", "u2", "k1", "d1"], answering: answer)
        let model = CleanDoneModel.make(clean: clean, screens: CleanCatalog.Screen.allCases, afterRun: nil)
        try check(model?.freedBytes == 4_500_000_000 && clean.preview == nil, "freed is measured, not the 7 GB planned: \(String(describing: model?.freedBytes))")
        try check(model?.trashBytes == gigabyte, "the Trash apart, never in freed")
        try check(model?.failures.map(\.kind) == [.noPermission, .inUse] && model?.failures.map(\.bytes) == [2 * gigabyte, 2 * gigabyte],
                  "two cause groups with what is left: \(String(describing: model?.failures))")
        try check(model?.freedByScreen == [.init(screen: .cachesLogs, bytes: 4_500_000_000)], "the bar's split is measured too")
        let row = clean.rowOutcome(for: "user-caches")
        try check(row?.reason?.hasPrefix("Partly removed: ") == true && row?.reason?.contains("os error") == false && row?.deletedBytes == 4_500_000_000,
                  "the release list's row says Partly removed and counts what was measured: \(String(describing: row))")
    }

    private static func theHoldsSpaceSentenceAppearsOnlyBelowHalf() throws {
        let freed = 10 * gigabyte
        try check(CleanDoneModel(freedBytes: freed, freeRise: 4 * Int64(gigabyte)).holdsSpaceLine != nil, "a rise under half: the sentence")
        try check(CleanDoneModel(freedBytes: freed, freeRise: 5 * Int64(gigabyte)).holdsSpaceLine == nil, "exactly half: no sentence")
        try check(CleanDoneModel(freedBytes: freed).holdsSpaceLine == nil && CleanDoneModel(freedBytes: 0, freeRise: 0).holdsSpaceLine == nil,
                  "no reading, or nothing freed: no sentence")
        try check(CleanDoneModel(freedBytes: freed, freeRise: 0).rising(6 * Int64(gigabyte)).holdsSpaceLine == nil,
                  "the later, larger reading takes the sentence away")
    }

    /// FG3: Empty Trash scans the Trash row again, then asks in red through the row's own confirmation; nothing runs without a yes.
    private static func emptyTrashConfirmsInRed() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories(categories())
        await clean.scan()?.value
        var shown: [ConfirmationCopy] = []
        var operations = CleanCardsOperations(clean: clean, navigation: CleanCardsNavigation(), screen: .filesTrash)
        operations.screenScoped = false
        operations.showConfirmation = { _, copy, _, decide in shown.append(copy); decide(false) }
        operations.emptyTrash()
        for _ in 0..<400 where shown.isEmpty { try await Task.sleep(nanoseconds: 5_000_000) }
        try check(shown.count == 1 && shown[0].title == "Empty the Trash?" && shown[0].isDestructive && shown[0].confirmLabel == "Empty Trash",
                  "Empty Trash confirms in red: \(shown)")
        let scanned = await engine.requestedIDs.last, executed = await engine.executed
        try check(scanned == ["trash"] && executed.isEmpty, "it scans the Trash row first and runs nothing when cancelled")
    }

    /// AC-H15: the release screen's rows say Partly removed with what was freed and left, and the cause in plain words.
    private static func releaseRowsSayPartlyRemovedAndTheCause() throws {
        let line = CleanCopy.causeLine(answer[1], trashRows: [])
        try check(line == "Partly removed: \(CleanCopy.bytes(gigabyte)) freed, \(CleanCopy.bytes(2 * gigabyte)) left. Needs Full Disk Access.",
                  "a partly removed row: \(String(describing: line))")
        try check(CleanCopy.causeLine(answer[0], trashRows: []) == nil && CleanCopy.causeLine(answer[2], trashRows: [])?.contains("cargo is running") == false,
                  "a removed row has no line; a cause line never carries the raw error")
        try check(answer[1].shownBytes == 2 * gigabyte, "a failed row shows what is left of it")
    }
}
