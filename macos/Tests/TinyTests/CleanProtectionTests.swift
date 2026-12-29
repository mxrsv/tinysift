import Foundation
import TinyEngine

/// Kept-path lifecycle against a fake engine that mirrors Rust's contract: a write needs a prior read at
/// the same revision, any failed write forgets that read, and nothing touches the real settings folder.
struct ProtectionScript {
    var rules: [FfiProtectionRule] = []
    var revision: UInt64 = 0
    /// Rust has scanned in this session; before that its reading has no discovery ID and no candidates.
    var discovered = false
    var unavailable: String?
    var loadError: FfiError?
    var writeError: (any Error)?
    /// An uncertain save: the change reached the store, then the call failed.
    var commitsBeforeWriteError = false
    var seen: UInt64?
    var loads = 0, keeps = 0, unkeeps = 0
    var holdLoads = false, holdWrites = false
    var heldLoads: [CheckedContinuation<Void, Never>] = []
    var heldWrites: [CheckedContinuation<Void, Never>] = []
    var markersDuringWrite: [String] = []
    var serial = 0

    /// Rust's rule: a path is kept inside a rule's path (or equal), and held when it carries one.
    func guards(for path: String) -> [FfiProtectionGuard] {
        rules.compactMap { rule in
            if CleanState.contains(rule.path, path) { return .kept(ruleId: rule.id, rulePath: rule.path) }
            if CleanState.contains(path, rule.path) { return .holdsKept(ruleId: rule.id, rulePath: rule.path) }
            return nil
        }
    }

    mutating func addRule(_ path: String) {
        serial += 1
        rules.append(FfiProtectionRule(id: "r\(serial)", path: path, scope: .directory, pathExists: true))
        revision += 1
    }
}

extension FakeCleanEngine {
    func configure(_ change: @Sendable (inout ProtectionScript) -> Void) { change(&script) }
    var counts: (loads: Int, keeps: Int, unkeeps: Int) { (script.loads, script.keeps, script.unkeeps) }
    var savedRules: [FfiProtectionRule] { script.rules }
    var savedRevision: UInt64 { script.revision }
    var writeMarkers: [String] { script.markersDuringWrite }
    var heldLoadCount: Int { script.heldLoads.count }
    var heldWriteCount: Int { script.heldWrites.count }
    func releaseLoad(at index: Int = 0) { script.heldLoads.remove(at: index).resume() }
    func releaseWrite(at index: Int = 0) { script.heldWrites.remove(at: index).resume() }

    private func protectionView() -> FfiProtection {
        let found = script.discovered
        let candidates = found ? currentCategories().flatMap { category in
            category.candidates.map { item in
                FfiCandidateProtection(candidateId: item.id, keepScope: category.desktopAction == .moveToTrash ? .directory : nil,
                                       guards: script.guards(for: item.path))
            }
        } : []
        return FfiProtection(discoveryId: found ? "d1" : nil, location: "/fixture/Tiny/clean-protection",
                             status: .available(revision: script.revision, rules: script.rules, candidates: candidates))
    }

    func cleanProtection() async throws -> FfiProtection {
        record("protection")
        script.loads += 1
        // The answer is what the store says now; a hold only delays it.
        let outcome: Result<FfiProtection, FfiError>
        if let error = script.loadError {
            outcome = .failure(error)
        } else if let detail = script.unavailable {
            script.seen = nil
            outcome = .success(FfiProtection(discoveryId: script.discovered ? "d1" : nil, location: "/fixture/Tiny/clean-protection",
                                             status: .unavailable(detail: detail)))
        } else {
            script.seen = script.revision
            outcome = .success(protectionView())
        }
        if script.holdLoads { await withCheckedContinuation { script.heldLoads.append($0) } }
        return try outcome.get()
    }

    func cleanKeep(_ candidateId: String, expectedRevision: UInt64) async throws -> FfiProtection {
        record("keep")
        script.keeps += 1
        return try await write(expected: expectedRevision) { script in
            guard let path = self.currentCategories().flatMap(\.candidates).first(where: { $0.id == candidateId })?.path else {
                throw FfiError.PreviewInvalid(detail: "unknown candidate \(candidateId); scan again")
            }
            if script.rules.contains(where: { $0.path == path }) { throw FfiError.InvalidInput(detail: "this path is already kept") }
            script.addRule(path)
        }
    }

    /// A path with `gone` in it is refused, as core refuses one that is not there.
    func cleanKeepPath(_ path: String, expectedRevision: UInt64) async throws -> FfiProtection {
        record("keepPath")
        return try await write(expected: expectedRevision) { script in
            if path.contains("gone") { throw FfiError.InvalidInput(detail: "there is nothing at that path") }
            script.addRule(path)
        }
    }

    /// Judged by name: `gone` is missing, `cloud` a cloud app's, `inside` in a folder looked in already.
    nonisolated func checkProjectFolders(_ folders: [String]) -> [FfiProjectFolder] {
        folders.map { $0.contains("gone") ? .missing : $0.contains("cloud") ? .cloud : $0.contains("inside") ? .alreadySearched : .searched }
    }

    func cleanUnkeep(_ ruleId: String, expectedRevision: UInt64) async throws -> FfiProtection {
        record("unkeep")
        script.unkeeps += 1
        return try await write(expected: expectedRevision) { script in
            guard script.rules.contains(where: { $0.id == ruleId }) else { throw FfiError.InvalidInput(detail: "there is no saved rule \(ruleId)") }
            script.rules.removeAll { $0.id == ruleId }
            script.revision += 1
        }
    }

    private func write(expected: UInt64, _ change: (inout ProtectionScript) throws -> Void) async throws -> FfiProtection {
        script.markersDuringWrite = marker?.pending.map(\.summary) ?? []
        if script.holdWrites { await withCheckedContinuation { script.heldWrites.append($0) } }
        guard script.seen == expected, expected == script.revision else {
            script.seen = nil
            throw FfiError.ProtectionChanged
        }
        if let error = script.writeError {
            if script.commitsBeforeWriteError { try change(&script) }
            script.seen = nil
            throw error
        }
        do { try change(&script) } catch { script.seen = nil; throw error }
        script.seen = script.revision
        return protectionView()
    }
}

/// Kept paths in the Clean state: Rust's projection drives selection, writes never claim more than Rust returned,
/// and every late or failed answer leaves the state honest.
@MainActor enum CleanProtectionTests {
    static func run() async throws {
        try await projectionDrivesSelection()
        try await totalsFollowRustOrder()
        try await successfulWritesAndRemoval()
        try await failedWritesAreNeverRepeated()
        try await externalChangeIsReloaded()
        try await markerFailureSendsNothing()
        try await busyGuardRefusesCompetingWork()
        try await lateLoadIsDropped()
        try modelDropsLateAndMismatchedAnswers()
        try await scanLoadsBeforeReadyAndOrderIsKept()
        try await unavailableStoreBlocksCleanupUntilRecovered()
        try await unreadableAnswerDuringPreviewIsReread()
        try await relaunchReloadsRules()
        try copyAndExclusions()
        try await unavailableDiagnosticsStayActionable()
        try await refusedRescanKeepsRulesReadable()
        try await absentRuleCanBeRemovedBeforeScanning()
        try await aRunTheRulesHoldSaysWhy()
        print("PASS: 18 protection checks (projection in selection, Rust-order totals, writes and removal, failed and uncertain writes, external change, marker failure, busy guard, late load, model identity, scan ordering, unavailable and recovered, preview-time reread, relaunch, copy, unavailable diagnostics, refused rescan, absent rule before scan, a confirmed run the rules hold says why)")
    }

    private static func absentRuleCanBeRemovedBeforeScanning() async throws {
        let (clean, engine, _, cleanup) = CleanTests.make()
        defer { cleanup() }
        await engine.configure {
            $0.rules = [FfiProtectionRule(id: "missing", path: "/fixture/absent", scope: .directory, pathExists: false)]
            $0.revision = 4
        }
        await clean.loadProtection(rebuildingPreview: false)?.value
        try check(clean.phase == .idle && clean.discovery == nil && clean.protection.rules.first?.pathExists == false,
                  "Settings can read a missing path's saved rule before any scan")
        try check(clean.canUnkeep("missing"), "the missing path does not prevent removing its rule")
        await clean.unkeep(rule: "missing")?.value
        let calls = await engine.callLog
        try check(clean.protection.rules.isEmpty && clean.selection.isEmpty && clean.discovery == nil && clean.preview == nil,
                  "removing a rule neither selects an item nor creates a scan or preview")
        try check(!calls.contains("discover") && !calls.contains("remove"), "rule management starts no cleanup or scan")
    }

    // MARK: Fixtures

    /// `p` carries the kept folder `keepdir`; `keep-f` sits inside it; `other` and `free` are unrelated.
    private static func nested() -> [FfiCleanCategory] {
        [CleanTests.category("dirs", candidates: [
            CleanTests.candidate("p", path: "/d/p"), CleanTests.candidate("keepdir", path: "/d/p/keep"),
            CleanTests.candidate("keep-f", path: "/d/p/keep/f"), CleanTests.candidate("other", path: "/d/p/other"),
            CleanTests.candidate("free", path: "/d/free")])]
    }

    private nonisolated static let keptPath = "/d/p/keep"

    private static func make(rules: [String] = [], now: @escaping () -> Date = Date.init)
        async -> (CleanState, FakeCleanEngine, InFlightMarker, () -> Void) {
        let (clean, engine, marker, cleanup) = CleanTests.make(now: now)
        await engine.useCategories(nested())
        await engine.configure { script in for path in rules { script.addRule(path) } }
        await engine.observeMarker(marker)
        return (clean, engine, marker, cleanup)
    }

    private static func waitFor(_ description: String, _ condition: () async -> Bool) async throws {
        for _ in 0..<5_000 {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(1))
        }
        throw CheckFailure(message: "timed out waiting for \(description)")
    }

    private static func ids(_ candidates: [FfiCleanCandidate]) -> Set<String> { Set(candidates.map(\.id)) }

    // MARK: Selection follows Rust's projection

    private static func projectionDrivesSelection() async throws {
        let (clean, engine, _, cleanup) = await make(rules: [keptPath])
        defer { cleanup() }
        await clean.scan()?.value
        try check(clean.protection.status == .available && clean.protection.heldIDs == ["p", "keepdir", "keep-f"],
                  "held: the folder that carries the rule, the rule path and what is inside it")
        try check(clean.selection == ["other", "free"], "preselection leaves held items out")
        clean.toggle(category: "dirs")
        try check(clean.selection.isEmpty, "a click with anything selected clears the category")
        clean.toggle(category: "dirs")
        try check(clean.selection == ["other", "free"], "the category toggle never adds a held item")
        clean.toggle(candidate: "p")
        clean.toggle(candidate: "keep-f")
        try check(clean.selection == ["other", "free"], "a held candidate cannot be ticked")
        let category = clean.categories[0]
        try check(clean.checkState(of: category) == .on && CleanState.checkState(category, selection: clean.selection) == .mixed,
                  "held items do not count against .on once the projection is passed")
        try check(ids(clean.effectiveSelection) == ["other", "free"] && clean.selectedBytes == 200, "totals count only what can move")
        await clean.requestPreview()?.value
        try check(clean.preview?.bytesSelected == clean.selectedBytes, "Swift total equals Rust's bytes")
        try check(CleanState.preselected(FfiDiscovery(discoveryId: "d1", categories: nested()), held: ["p"]).contains("p") == false
                  && CleanState.preselected(FfiDiscovery(discoveryId: "d1", categories: nested())).contains("p"),
                  "preselected honours held and keeps its old behaviour without it")
        let counts = await engine.counts
        try check(counts.keeps == 0 && counts.unkeeps == 0, "reading rules writes nothing")
    }

    /// Rust drops held items before it merges overlaps, so a held folder still lets its selected child count.
    private static func totalsFollowRustOrder() async throws {
        let (clean, engine, _, cleanup) = await make()
        defer { cleanup() }
        await clean.scan()?.value
        try check(clean.selection.count == 5, "no rules: everything starts selected")
        await clean.requestPreview()?.value
        try check(ids(clean.effectiveSelection) == ["p", "free"] && clean.selectedBytes == clean.preview?.bytesSelected,
                  "overlaps merge into the selected folder")
        // The rules changed behind Swift's back: Rust reports the held items, Swift's reading is stale.
        await engine.configure { $0.addRule(keptPath) }
        await clean.requestPreview()?.value
        guard let preview = clean.preview else { throw CheckFailure(message: "preview") }
        let protected = Set(preview.excluded.filter(\.isProtected).map(\.candidateId))
        try check(protected == ["p", "keepdir", "keep-f"], "Rust excludes the held items with a typed reason")
        try check(ids(clean.effectiveSelection) == ["other", "free"] && clean.selectedBytes == preview.bytesSelected && preview.bytesSelected == 200,
                  "protected exclusions go before the overlap merge: the child still counts, as in Rust")
    }

    /// The rules stop permitting cleanup while the confirmation is open: nothing runs, and the sheet says why instead of nothing
    /// (widget-board Status, 2026-12-16: a Clean refused after its confirmation left the Review sheet with no word).
    private static func aRunTheRulesHoldSaysWhy() async throws {
        let (clean, engine, _, cleanup) = await make()
        defer { cleanup() }
        await clean.scan()?.value
        clean.openReview()
        await waitUntilIdle(clean)
        guard let preview = clean.preview, clean.requestMove() != nil else { throw CheckFailure(message: "preview and confirmation") }
        _ = clean.protection.begin(.loading)
        try check(clean.finishConfirmation(true, previewId: preview.previewId) == nil, "nothing runs while the rules are being read")
        try check(clean.error?.message == CleanCopy.protectionWorking, "and the sheet says why: \(String(describing: clean.error?.message))")
        let executed = await engine.executed
        try check(executed.isEmpty, "nothing was sent")
    }

    // MARK: Writes

    private static func successfulWritesAndRemoval() async throws {
        let (clean, engine, marker, cleanup) = await make()
        defer { cleanup() }
        await clean.scan()?.value
        clean.openReview()
        await waitUntilIdle(clean)
        guard let first = clean.preview, clean.requestMove() != nil else { throw CheckFailure(message: "preview and confirmation") }
        await engine.configure { $0.holdWrites = true }
        let save = clean.keep(candidate: "keepdir")
        try check(save != nil && clean.preview == nil && clean.pendingConfirmation == nil,
                  "preview and confirmation are dropped before the write is requested")
        try check(clean.protection.work == .saving && clean.protection.rules.isEmpty && clean.protection.heldIDs.isEmpty
                  && clean.selection.count == 5, "nothing is claimed while the write is in flight")
        try check(clean.actions.running?.summary.contains("Always keep") == true && marker.pending.count == 1, "a durable marker covers the write")
        try check(clean.isBusy && clean.scan() == nil && clean.requestPreview() == nil && clean.requestMove() == nil
                  && clean.keep(candidate: "other") == nil && clean.unkeep(rule: "r1") == nil, "scan, preview, move and other writes are refused")
        clean.toggle(candidate: "free")
        try check(clean.selection.contains("free"), "selection is frozen during the write")
        try await waitFor("the write") { await engine.heldWriteCount == 1 }
        await engine.configure { $0.holdWrites = false }
        await engine.releaseWrite()
        await save?.value
        let written = await engine.writeMarkers
        try check(written.contains { $0.contains("Always keep") }, "the engine saw the marker")
        try check(clean.protection.rules.map(\.path) == [keptPath] && clean.protection.revision == 1 && clean.protection.work == nil,
                  "the saved list is what Rust returned")
        try check(clean.selection == ["other", "free"], "newly protected selections are dropped")
        try check(clean.protection.notice?.tone == .success && clean.protection.notice?.text.contains("Kept") == true, "the success notice follows Rust's answer")
        try check(marker.pending.isEmpty && clean.actions.running == nil, "marker and guard released")
        try check(clean.preview != nil && clean.preview?.bytesSelected == clean.selectedBytes && clean.preview?.excluded.isEmpty == true,
                  "the open sheet gets a new preview for the new selection")
        try check(clean.finishConfirmation(true, previewId: first.previewId) == nil, "the old confirmation cannot execute")

        let before = clean.selection
        let ruleId = clean.protection.rules[0].id
        await clean.unkeep(rule: ruleId)?.value
        try check(clean.protection.rules.isEmpty && clean.protection.revision == 2 && clean.protection.heldIDs.isEmpty, "removal is read back from Rust")
        try check(clean.selection == before, "removing a rule never selects or refills anything")
        try check(clean.protection.notice?.text.contains("Nothing was selected") == true, "removal says it selected nothing")
        clean.toggle(candidate: "keepdir")
        try check(clean.selection.contains("keepdir"), "only an explicit click selects the freed item")
        let executed = await engine.executed
        try check(executed.isEmpty, "nothing executed")
    }

    private static func waitUntilIdle(_ clean: CleanState) async {
        while clean.previewLoading || clean.protection.work != nil { await Task.yield() }
    }

    private static func failedWritesAreNeverRepeated() async throws {
        typealias Case = (name: String, error: any Error, commits: Bool, tone: ActionNotice.Tone)
        let cases: [Case] = [
            ("not saved", FfiError.ProtectionNotSaved(detail: "disk full"), false, .failure),
            ("changed", FfiError.ProtectionChanged, false, .warning),
            ("uncertain save", FfiError.ProtectionSaveUncertain(detail: "fsync"), true, .unknown),
            ("busy", FfiError.Busy, false, .warning),
            ("unreadable", FfiError.ProtectionUnavailable(detail: "gone"), false, .failure),
            ("bridge failure", CocoaError(.featureUnsupported), false, .unknown)]
        for failing in cases {
            let (clean, engine, marker, cleanup) = await make()
            defer { cleanup() }
            await clean.scan()?.value
            let error = failing.error
            await engine.configure { $0.writeError = error; $0.commitsBeforeWriteError = failing.commits }
            await clean.keep(candidate: "keepdir")?.value
            let counts = await engine.counts
            try check(counts.keeps == 1, "\(failing.name): the write is sent once and never repeated")
            try check(counts.loads == 2 && clean.protection.status == .available, "\(failing.name): the list is read again, read-only")
            try check(marker.pending.isEmpty && clean.actions.running == nil && clean.protection.work == nil, "\(failing.name): guard and marker released")
            try check(clean.protection.notice?.tone == failing.tone, "\(failing.name): notice tone")
            if failing.commits {
                try check(clean.protection.rules.map(\.path) == [keptPath] && clean.selection == ["other", "free"],
                          "\(failing.name): the reload shows the commit and drops what it holds")
            } else {
                try check(clean.protection.rules.isEmpty && clean.selection.count == 5, "\(failing.name): nothing is claimed or dropped")
            }
            if failing.name == "bridge failure" {
                try check(clean.actions.notice?.tone == .unknown, "\(failing.name): unknown outcome is posted")
            }
            if failing.name == "not saved" {
                await engine.configure { $0.writeError = nil }
                await clean.keep(candidate: "keepdir")?.value
                let saved = await engine.savedRules
                try check(saved.count == 1 && clean.protection.rules.count == 1, "after the reload a deliberate new write works")
            }
        }
    }

    /// Another process saved a rule: this write fails as changed, and the reload shows that rule.
    private static func externalChangeIsReloaded() async throws {
        let (clean, engine, _, cleanup) = await make()
        defer { cleanup() }
        await clean.scan()?.value
        await engine.configure { $0.addRule("/d/free") }
        await clean.keep(candidate: "keepdir")?.value
        let counts = await engine.counts
        let saved = await engine.savedRules
        try check(counts.keeps == 1 && saved.map(\.path) == ["/d/free"], "the stale write saved nothing")
        try check(clean.protection.revision == 1 && clean.protection.rules.map(\.path) == ["/d/free"] && clean.protection.heldIDs == ["free"],
                  "the reload shows the external rule")
        try check(!clean.selection.contains("free") && clean.selection.count == 4, "what the external rule holds leaves the selection")
        try check(clean.protection.notice?.text.contains("changed") == true, "the user is told the list changed")
    }

    private static func markerFailureSendsNothing() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-protection-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let blocker = directory.appendingPathComponent("file")
        guard FileManager.default.createFile(atPath: blocker.path, contents: Data()) else { throw CheckFailure(message: "blocker file") }
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited },
                                  marker: InFlightMarker(directory: blocker.appendingPathComponent("markers")))
        let engine = FakeCleanEngine()
        await engine.useCategories(nested())
        let clean = CleanState(engine: engine, actions: actions)
        await clean.scan()?.value
        try check(clean.keep(candidate: "keepdir") == nil, "no write without a durable marker")
        let counts = await engine.counts
        try check(counts.keeps == 0 && clean.protection.rules.isEmpty && clean.protection.work == nil && actions.running == nil,
                  "the engine is never asked, nothing is claimed")
        try check(clean.protection.notice?.text.contains("not started") == true, "the refusal is shown")
    }

    private static func busyGuardRefusesCompetingWork() async throws {
        let (clean, engine, _, cleanup) = await make(rules: [keptPath])
        defer { cleanup() }
        await clean.scan()?.value
        let other = UUID()
        _ = clean.actions.beginTracked(other, summary: "Quit “sleep” (PID 7)")
        try check(!clean.canKeep("free") && clean.keep(candidate: "free") == nil && clean.unkeep(rule: "r1") == nil,
                  "another tracked action refuses rule writes")
        clean.actions.endTracked(other)
        try check(clean.canKeep("free") && clean.canUnkeep("r1") && !clean.canKeep("keepdir") && !clean.canKeep("missing"),
                  "an already kept or unknown candidate cannot be kept")
        let counts = await engine.counts
        try check(counts.keeps == 0 && counts.unkeeps == 0, "nothing was sent")
    }

    // MARK: Identity

    private static func lateLoadIsDropped() async throws {
        let (clean, engine, _, cleanup) = await make()
        defer { cleanup() }
        await clean.scan()?.value
        await engine.configure { $0.holdLoads = true }
        let late = clean.loadProtection()
        try await waitFor("the first load") { await engine.heldLoadCount == 1 }
        await engine.configure { $0.addRule(keptPath) }
        let rescan = clean.scan()
        try check(rescan != nil && clean.protection.status == .notLoaded, "a rescan drops the load in flight")
        try await waitFor("the scan's load") { await engine.heldLoadCount == 2 }
        await engine.releaseLoad(at: 1)
        await rescan?.value
        try check(clean.phase == .ready && clean.protection.revision == 1 && clean.selection == ["other", "free"], "the scan's own reading applies")
        await engine.releaseLoad(at: 0)
        await late?.value
        try check(clean.protection.revision == 1 && clean.protection.rules.count == 1 && clean.protection.heldIDs == ["p", "keepdir", "keep-f"],
                  "the older answer, which saw no rules, cannot replace it")
    }

    private static func modelDropsLateAndMismatchedAnswers() throws {
        func reading(_ discovery: String?, rules: [FfiProtectionRule] = [], held: [String] = []) -> FfiProtection {
            FfiProtection(discoveryId: discovery, location: "/x", status: .available(
                revision: 3, rules: rules, candidates: held.map { FfiCandidateProtection(candidateId: $0, keepScope: .file, guards: [.tinyStorage]) }))
        }
        let model = CleanProtectionState()
        let save = model.begin(.saving)
        model.invalidate()
        try check(!model.apply(reading("d1", held: ["a"]), for: save, discoveryId: "d1") && model.status == .notLoaded && model.heldIDs.isEmpty,
                  "a late save answer after a new scan is dropped")
        let first = model.begin(.loading)
        let second = model.begin(.loading)
        try check(!model.apply(reading("d1"), for: first, discoveryId: "d1") && model.work == .loading, "an older request never ends the newer one")
        try check(model.apply(reading("d9", held: ["a"]), for: second, discoveryId: "d1"), "the newest request is consumed")
        try check(model.status == .failed(message: CleanCopy.protectionOutOfDate) && model.heldIDs.isEmpty && !model.permitsCleanup,
                  "a reading of another scan is never used")
        let third = model.begin(.loading)
        try check(model.apply(reading("d1", held: ["a"]), for: third, discoveryId: "d1") && model.isHeld("a") && model.permitsCleanup, "a matching reading applies")
        let fourth = model.begin(.loading)
        model.apply(FfiProtection(discoveryId: nil, location: "/x", status: .unavailable(detail: "unreadable")), for: fourth, discoveryId: "d1")
        try check(model.status == .unavailable(detail: "unreadable") && model.heldIDs.isEmpty && model.rules.isEmpty
                  && model.blockedReason?.contains("Reason: unreadable") == true,
                  "an unreadable store is not an empty list")
        let fifth = model.begin(.loading)
        model.fail("read failed", for: fifth)
        try check(model.status == .failed(message: "read failed") && model.blockedReason == "read failed", "a failed read blocks with its message")
    }

    /// Rust refuses a scan (Busy, untrusted home) before it drops its last discovery, while Swift has already
    /// dropped its own. The rules must stay readable and removable rather than "belong to another scan" for good.
    private static func refusedRescanKeepsRulesReadable() async throws {
        let (clean, engine, _, cleanup) = await make(rules: [keptPath])
        defer { cleanup() }
        await clean.scan()?.value
        await engine.failDiscover(with: .Busy)
        await clean.scan()?.value
        try check(clean.phase == .idle && clean.discovery == nil && clean.error != nil, "the refused scan leaves nothing on screen")
        await clean.loadProtection()?.value
        guard let rule = clean.protection.rules.first else {
            throw CheckFailure(message: "the saved rules are listed after a refused scan: \(clean.protection.status)")
        }
        try check(clean.protection.status == .available && clean.protection.heldIDs.isEmpty && clean.canUnkeep(rule.id),
                  "rules apply without a candidate projection, and can be removed")
        await engine.failDiscover(with: nil)
        await clean.scan()?.value
        try check(clean.phase == .ready && clean.protection.status == .available && clean.protection.isHeld("keepdir"),
                  "the next scan projects the rules again")
    }

    // MARK: Ordering, recovery, relaunch

    private static func scanLoadsBeforeReadyAndOrderIsKept() async throws {
        let (clean, engine, _, cleanup) = await make(rules: [keptPath])
        defer { cleanup() }
        await engine.configure { $0.holdLoads = true }
        let scan = clean.scan()
        try await waitFor("the load") { await engine.heldLoadCount == 1 }
        try check(clean.phase == .scanning && clean.discovery == nil && !clean.canReview && clean.protection.work == .loading
                  && !clean.protection.permitsCleanup, "discovery is not offered, and Move stays off, until the rules are read")
        await engine.releaseLoad()
        await scan?.value
        try check(clean.phase == .ready && clean.selection == ["other", "free"], "ready after the reading, with held items out of the selection")
        await engine.configure { $0.holdLoads = false }
        await clean.requestPreview()?.value
        await clean.keep(candidate: "free")?.value
        let log = await engine.callLog
        try check(log == ["discover", "protection", "preview", "keep"], "scan, then read, then preview, then write: \(log)")
    }

    private static func unavailableStoreBlocksCleanupUntilRecovered() async throws {
        let (clean, engine, _, cleanup) = await make()
        defer { cleanup() }
        await engine.configure { $0.unavailable = "settings folder missing" }
        await clean.scan()?.value
        try check(clean.phase == .ready && !clean.categories.isEmpty, "the scan stays readable")
        try check(clean.protection.status == .unavailable(detail: "settings folder missing") && clean.selection.isEmpty && !clean.protection.permitsCleanup,
                  "no reading means no cleanup and nothing preselected")
        clean.toggle(candidate: "free")
        try check(clean.selection == ["free"] && clean.canReview, "items can still be inspected and ticked")
        try check(clean.requestPreview() == nil && clean.requestMove() == nil && clean.error?.message.contains("Reason: settings folder missing") == true
                  && !clean.canKeep("free"), "preview, Move and Always keep are blocked with the recovery text")
        clean.openReview()
        try check(clean.reviewing && clean.preview == nil, "the sheet opens without a preview")
        clean.closeReview()
        await engine.configure { $0.unavailable = nil }
        await clean.loadProtection()?.value
        let counts = await engine.counts
        let revision = await engine.savedRevision
        try check(clean.protection.status == .available && clean.selection == ["free"] && counts.keeps == 0 && counts.unkeeps == 0
                  && revision == 0, "Retry only reads: nothing was written, reset or selected")
        let preview = clean.requestPreview()
        try check(preview != nil, "cleanup works again")
        await preview?.value

        let (busy, busyEngine, _, cleanupBusy) = await make()
        defer { cleanupBusy() }
        await busyEngine.configure { $0.loadError = .Busy }
        await busy.scan()?.value
        guard case .failed(let message) = busy.protection.status else { throw CheckFailure(message: "a busy read is a failed read") }
        try check(message.contains("another operation") && busy.phase == .ready && busy.selection.isEmpty, "a busy read blocks cleanup and keeps the scan")
        await busyEngine.configure { $0.loadError = nil }
        await busy.loadProtection()?.value
        try check(busy.protection.status == .available, "Retry recovers from a failed read")
    }

    /// The recovery banner must retain the actual store failure, rather than send every failure to a folder check.
    static func unavailableDiagnosticsStayActionable() async throws {
        for detail in ["the saved rules are malformed: invalid JSON at line 1", "the saved protection at /fixture/settings is incomplete",
                       "the saved rules are invalid: unsupported schema version 99"] {
            let (clean, engine, _, cleanup) = await make()
            defer { cleanup() }
            await engine.configure { $0.unavailable = detail }
            await clean.scan()?.value
            let reason = clean.protection.blockedReason ?? ""
            try check(reason.contains(detail) && reason.contains("valid") && reason.contains("never resets"),
                      "the unavailable banner exposes the specific failure with valid-settings guidance")
            clean.openReview(category: "dirs")
            try check(clean.reviewing && clean.selection.isEmpty && !clean.protection.permitsCleanup
                      && clean.requestPreview() == nil && clean.requestMove() == nil, "inspection remains available while cleanup stays blocked")
            clean.closeReview()
            await clean.loadProtection()?.value
            let counts = await engine.counts
            let executed = await engine.executed
            try check(clean.protection.status == .unavailable(detail: detail) && counts.keeps == 0 && counts.unkeeps == 0
                      && executed.isEmpty, "Retry preserves the error and never resets rules or executes cleanup")
        }
    }

    /// Rust could not check the rules while previewing: Swift reads them again instead of showing "available".
    private static func unreadableAnswerDuringPreviewIsReread() async throws {
        let (clean, engine, _, cleanup) = await make()
        defer { cleanup() }
        await clean.scan()?.value
        await engine.failPreview(with: .ProtectionUnavailable(detail: "removed"))
        await engine.configure { $0.unavailable = "removed" }
        await clean.requestPreview()?.value
        await waitUntilIdle(clean)
        try check(clean.protection.status == .unavailable(detail: "removed") && !clean.protection.permitsCleanup, "the status follows the new reading")
        try check(clean.error?.message.contains("kept paths") == true, "the preview error stays visible")
        await engine.failPreview(with: nil)
        await engine.configure { $0.unavailable = nil }
        await clean.loadProtection()?.value
        try check(clean.protection.status == .available && clean.error == nil && clean.canUpdatePreview, "after recovery a new preview may be asked")
    }

    private static func relaunchReloadsRules() async throws {
        let (clean, engine, _, cleanup) = await make()
        defer { cleanup() }
        await clean.scan()?.value
        await clean.keep(candidate: "keepdir")?.value
        try check(clean.protection.rules.count == 1, "saved in the first run")
        // A new process: the rules persist, the session has not scanned.
        await engine.configure { $0.discovered = false; $0.seen = nil }
        let (second, _, _, cleanupSecond) = CleanTests.make()
        defer { cleanupSecond() }
        let fresh = CleanState(engine: engine, actions: second.actions)
        try check(fresh.protection.status == .notLoaded && fresh.protection.rules.isEmpty, "a fresh state knows nothing yet")
        await fresh.loadProtection()?.value
        try check(fresh.protection.status == .available && fresh.protection.rules.map(\.path) == [keptPath] && fresh.protection.heldIDs.isEmpty,
                  "the rules are loaded without a scan")
        await fresh.scan()?.value
        try check(fresh.selection == ["other", "free"] && fresh.protection.heldIDs == ["p", "keepdir", "keep-f"], "the next scan honours the saved rule")
    }

    private static func copyAndExclusions() throws {
        let held = FfiPreviewExclusion(candidateId: "a", path: "/a", reason: .protected(heldBy: .tinyStorage))
        let review = FfiPreviewExclusion(candidateId: "b", path: "/b", reason: .coversUnselected(candidateIds: ["c"]))
        try check(held.isProtected && !held.blocksReview && review.blocksReview && !review.isProtected, "exclusion kinds are distinct")
        try check(CleanCopy.protectionLoadFailed(FfiError.Busy).contains("another operation")
                  && CleanCopy.protectionLoadFailed(FfiError.ProtectionUnavailable(detail: "x")).contains("Retry"), "read failure copy")
        try check(CleanCopy.protectionWriteFailed(FfiError.ProtectionSaveUncertain(detail: "x"), summary: "S").tone == .unknown
                  && CleanCopy.protectionWriteFailed(FfiError.ProtectionNotSaved(detail: "x"), summary: "S").text.contains("not saved")
                  && CleanCopy.protectionWriteFailed(CocoaError(.fileReadUnknown), summary: "S").text.contains("Nothing is repeated"),
                  "write failure copy")
        try check(CleanCopy.keepSummary("/Users/you/a", home: "/Users/you") == "Always keep ~/a"
                  && CleanCopy.protectionRemoved("/x").text.contains("Nothing was selected"), "marker and removal copy")
    }
}
