#if TINY_SNAPSHOTS
import AppKit
import os
import SwiftUI
import TinyEngine

/// Shared by the `review-*` snapshot scenes and the interactive fixture window.
enum ReviewFixture {
    static let home = "/Users/you"

    /// Selected after the scan; claude (kept by a rule), a-ips (moves with its selected parent),
    /// the review item inside jetbrains, two Downloads files and the active project stay unselected. The system caches
    /// (as administrator), a runtime (requested) and the Trash row (emptied) show every permanent route.
    static let selection: Set<String> = [
        "diagnostic", "b-ips", "jetbrains", "rust-a", "rust-b", "node-a", "venv-a", "cache-code", "cache-code-dup", "cache-old",
        "cache-long", "cache-empty", "cache-partial", "cache-locked", "dl-installer", "dl-recovery",
        "sim-dyld", "runtime-ios", "uv-cache", "trash-row"]

    /// One item per route: deleted (build output), as administrator, a runtime's removal requested, pruned (uv), moved
    /// to the Trash (a download) and the Trash emptied: the `review-clean` scene.
    static let routes: Set<String> = ["rust-a", "sim-dyld", "runtime-ios", "uv-cache", "dl-installer", "trash-row"]

    /// A rule that keeps a listed item, one whose path is missing now, and a file rule inside a listed folder,
    /// so that folder shows as held by a kept path.
    static func rules() -> [FfiProtectionRule] {
        [FfiProtectionRule(id: "fixture-1", path: "\(home)/Library/Logs/Claude", scope: .directory, pathExists: true),
         FfiProtectionRule(id: "fixture-2", path: "\(home)/Developer/archived-app/node_modules", scope: .directory, pathExists: false),
         FfiProtectionRule(id: "fixture-3", path: "\(home)/Developer/landing-v1/node_modules/.cache/manifest.json", scope: .file, pathExists: true)]
    }

    /// Scan, set the selection to `ids` through the real toggles, then ask for the preview.
    @MainActor static func prepare(_ clean: CleanState, selecting ids: Set<String>) async {
        await clean.scan()?.value
        for id in clean.selection.symmetricDifference(ids) { clean.toggle(candidate: id) }
        await clean.requestPreview()?.value
    }
}

/// Kept paths for fixture engines: Rust's projection, computed per component from fixed rules. It writes nothing.
struct FixtureProtection {
    var rules: [FfiProtectionRule]
    var revision: UInt64 = 0

    /// A path is kept inside a rule's path (or equal), and held when it carries one.
    func guards(for path: String) -> [FfiProtectionGuard] {
        rules.compactMap { rule in
            if CleanReviewPresentation.contains(rule.path, path) { return .kept(ruleId: rule.id, rulePath: rule.path) }
            if CleanReviewPresentation.contains(path, rule.path) { return .holdsKept(ruleId: rule.id, rulePath: rule.path) }
            return nil
        }
    }

    /// Fixture files are the ones with these extensions; dots in folder names ("com.example.Tool") do not make a file.
    func scope(of path: String) -> FfiProtectionScope {
        ["ips", "xip", "pdf", "txt"].contains(URL(fileURLWithPath: path).pathExtension) ? .file : .directory
    }

    func reading(candidates: [FfiCleanCandidate], discoveryId: String, location: String) -> FfiProtection {
        FfiProtection(discoveryId: discoveryId, location: location, status: .available(
            revision: revision, rules: rules,
            candidates: candidates.map { FfiCandidateProtection(candidateId: $0.id, keepScope: scope(of: $0.path), guards: guards(for: $0.path)) }))
    }
}

/// Display-only data for the `review-*` scenes and the interactive fixture: every group, the
/// review matrix (duplicate names and paths, long paths, missing owner, known zero, partial and
/// unreadable sizes, private files, a folder that moves with its parent and folders Rust
/// leaves out). It never executes anything. The `showcase` data (`LandingFixture`) is a plain
/// developer's Mac for the website's landing scenes, without the matrix's edge cases.
struct DisplayCleanEngine: CleanEngine {
    /// What the display engine says about kept paths. It never saves one.
    enum Protection {
        case rules([FfiProtectionRule])
        /// The first reading succeeds (the scan); every later one fails, as a store that stops being readable.
        case failsAfterFirstRead
    }

    /// Which fixed categories a scan "finds".
    enum Data {
        /// The review matrix below: every edge case the review sheet and Clean screen must handle.
        case matrix
        /// `LandingFixture.cleanCategories()`: realistic names and sizes for the website.
        case showcase
        /// Every place came back empty: the Clean nothing stage.
        case none
    }

    /// What a confirmed preview "returns". Nothing is ever removed.
    enum Run {
        /// Refused: the display engine never cleans.
        case refused
        case report(FfiRemovalReport)
        /// Every item not attempted, as when the authentication dialog is cancelled.
        case authenticationCancelled
        /// Reports the first administrator item, then waits until it is cancelled: the dialog scene.
        case waitsForAuthentication
    }

    let data: Data
    let protection: Protection
    /// The scan reports its first category, then waits until it is cancelled: the scanning scene.
    let stallsScan: Bool
    /// The scan fails as core would when something else is running.
    let failsScan: Bool
    let run: Run
    private let reads = OSAllocatedUnfairLock(initialState: 0)
    /// The last preview, so a run can answer for its items.
    private let lastPreview = OSAllocatedUnfairLock<FfiPreview?>(initialState: nil)

    /// The place count the stage scenes show, as the core's exported list will give it.
    static let fixturePlaceCount = 29

    func visibleCleanPlaceCount() async -> Int? { Self.fixturePlaceCount }

    init(data: Data = .matrix, protection: Protection = .rules([]), stallsScan: Bool = false, failsScan: Bool = false,
         run: Run = .refused) {
        self.data = data
        self.protection = protection
        self.stallsScan = stallsScan
        self.failsScan = failsScan
        self.run = run
    }

    private static let home = ReviewFixture.home
    private static let logs = "\(home)/Library/Logs"

    /// 12:00 UTC, so the abbreviated date reads the same in every time zone.
    static func day(_ year: Int, _ month: Int, _ day: Int) -> Int64 {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return Int64(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!.timeIntervalSince1970)
    }

    static func item(_ id: String, _ path: String, _ size: UInt64, _ risk: FfiRisk = .safe, unreadable: UInt64 = 0,
                     upperBound: Bool = false, _ evidence: [FfiEvidence]) -> FfiCleanCandidate {
        FfiCleanCandidate(id: id, path: path, sizeBytes: size, unreadableEntries: unreadable, risk: risk, evidence: evidence,
                          sizeIsUpperBound: upperBound)
    }

    /// The section as Rust's `category_section` gives it: build output by ID, otherwise by how the items come back.
    static func section(_ id: String, _ comesBack: FfiComesBack) -> FfiCleanSection {
        if ["node-modules", "rust-targets", "build-folders"].contains(id) { return .buildOutput }
        switch comesBack {
        case .rebuild, .redownload, .appRecreates: return .rebuilt
        case .trashOnly, .notRecoverable: return .yourFiles
        }
    }

    static func category(_ id: String, _ label: String, _ reason: String, _ risk: FfiRisk, _ comesBack: FfiComesBack,
                         _ items: [FfiCleanCandidate], status: FfiCategoryStatus = .found,
                         desktop: FfiDesktopAction = .moveToTrash, refused: [FfiRefusedPath] = [],
                         needsAdmin: Bool = false, prunes: Bool = false) -> FfiCleanCategory {
        FfiCleanCategory(id: id, label: label, inclusionReason: reason, family: "dev", risk: risk, status: status,
                         desktopAction: desktop, candidates: items, totalBytes: items.reduce(0) { $0 + $1.sizeBytes },
                         unreadable: [], refused: refused, comesBack: comesBack, section: section(id, comesBack), needsAdmin: needsAdmin,
                         prunes: prunes)
    }

    private func categories() -> [FfiCleanCategory] {
        switch data {
        case .matrix: Self.matrixCategories()
        case .showcase: LandingFixture.cleanCategories()
        case .none: []
        }
    }

    static func matrixCategories() -> [FfiCleanCategory] {
        let seen: [FfiEvidence] = [.modified(at: day(2026, 9, 30))]
        let log = { (id: String, path: String, size: UInt64, risk: FfiRisk) in item(id, "\(logs)/\(path)", size, risk, seen) }
        let dev = "\(home)/Developer", downloads = "\(home)/Downloads", caches = "\(home)/Library/Caches"
        let recent: [FfiEvidence] = [.modified(at: day(2026, 10, 21))]
        let runtime = { (id: String, uuid: String, name: String, version: String, build: String, size: UInt64) in
            item(id, "<simulator-runtime:\(uuid)>", size, .review,
                 [.simulatorRuntime(identifier: "com.apple.CoreSimulator.SimRuntime.\(name)", version: version, build: build)])
        }
        let longCache = "\(caches)/com.example.analytics-suite.enterprise-edition.background-helper/ThumbnailCache/Version-17/Persistent/SharedVariants"
        return [
            category("user-logs", "User logs", "Sample", .safe, .appRecreates, [
                log("jetbrains", "JetBrains", 120_000_000, .safe), log("diagnostic", "DiagnosticReports", 40_000_000, .safe),
                log("claude", "Claude", 41_600_000, .safe)]),
            category("crash-reports", "Crash reports", "Sample", .safe, .appRecreates, [
                log("a-ips", "DiagnosticReports/a.ips", 20_000_000, .safe), log("b-ips", "DiagnosticReports/b.ips", 20_000_000, .safe)]),
            category("jetbrains-logs", "JetBrains logs", "Sample", .review, .appRecreates, [
                log("idea", "JetBrains/IntelliJIdea2026.2", 120_000_000, .review)]),
            // Build output is a Review category: idle projects in git are Safe items, the rest (outside git, active) Review.
            category("rust-targets", "Rust build output", "Cargo target folders inside projects.", .review,
                     .rebuild(command: "cargo build"), [
                        item("rust-a", "\(dev)/old-parser/target", 2_100_000_000, .safe,
                             [.manifestModified(file: "Cargo.toml", at: day(2026, 3, 2)), .lastCommit(at: day(2026, 3, 9)), .workTreeClean]),
                        item("rust-b", "\(dev)/scratch-cli/target", 640_000_000, .review,
                             [.manifestModified(file: "Cargo.toml", at: day(2026, 2, 11)), .notGitRepo]),
                        item("rust-c", "\(dev)/tinysift-core/target", 5_400_000_000, .review,
                             [.manifestModified(file: "Cargo.toml", at: day(2026, 10, 22)), .lastCommit(at: day(2026, 10, 23))])]),
            category("node-modules", "node_modules", "Installed packages inside projects.", .review,
                     .rebuild(command: "npm, pnpm or yarn install"), [
                        item("node-a", "\(dev)/landing-v1/node_modules", 880_000_000, .safe,
                             [.manifestModified(file: "package.json", at: day(2026, 4, 18)), .lastCommit(at: day(2026, 4, 20)), .workTreeClean])],
                     refused: [FfiRefusedPath(path: "\(dev)/client-portal/node_modules",
                                              reason: "git could not tell whether it holds tracked files (xcrun: error: invalid active developer path (/Library/Developer/CommandLineTools), missing xcrun at: /Library/Developer/CommandLineTools/usr/bin/xcrun)")]),
            category("system-simulator-caches", "System simulator caches",
                     "Caches CoreSimulator keeps for all accounts in /Library/Developer/CoreSimulator/Caches and builds again when a simulator boots.",
                     .safe, .appRecreates, [item("sim-dyld", "/Library/Developer/CoreSimulator/Caches/dyld", 13_670_000_000, .safe, recent)],
                     desktop: .deleteAsAdministrator, needsAdmin: true),
            category("simulator-runtimes", "Simulator runtimes",
                     "Simulator runtimes that are ready and deletable and that no simulator device uses, per xcrun simctl.", .review, .redownload, [
                        runtime("runtime-ios", "6C1E0E43-0C11-4E86-9F43-2B8A3C1A9D21", "iOS-26-0", "26.0.1", "23A8464", 8_420_000_000),
                        runtime("runtime-watch", "A93F51D7-52E2-4C40-8E0B-7D1C5E8F0B44", "watchOS-12-0", "12.0", "23R352", 4_130_000_000)],
                     desktop: .requestRemoval),
            category("simulator-runtime-images", "Simulator runtime images",
                     "Simulator runtime images in the CoreSimulator image registry, found without Xcode.", .review, .redownload, [
                        runtime("image-tvos", "0B6F3C2D-8E1A-4F5B-9C7D-3E2A1B0C9D8E", "tvOS-26-0", "26.0", "23J352", 3_900_000_000)],
                     desktop: .reportOnly(reason: .xcodeNotInstalled)),
            // Review since core 5ac2ad8: a prune is permanent, so uv is ticked by hand.
            category("uv", "uv cache", "uv's package cache; uv cache prune removes what no environment uses.", .review, .redownload, [
                item("uv-cache", "\(home)/.cache/uv", 1_095_000_000, .review, upperBound: true, recent)]),
            category("pnpm", "pnpm store", "pnpm's content-addressed store; pnpm store prune removes packages no project uses.",
                     .review, .redownload, [item("pnpm-store", "\(home)/Library/pnpm/store/v11", 716_000_000, .review, recent)]),
            category("python-venvs", "Python virtualenvs", "Virtualenvs in projects idle for 30+ days.", .review,
                     .rebuild(command: "python -m venv .venv"), [
                        item("venv-a", "\(dev)/ml-notes/.venv", 1_400_000_000, .review,
                             [.manifestModified(file: "requirements.txt", at: day(2026, 1, 14)), .venvMarker, .notGitRepo])]),
            category("user-caches", "App caches", "Per-app cache folders in ~/Library/Caches.", .safe, .appRecreates, [
                item("cache-code", "\(caches)/com.microsoft.VSCode", 310_000_000, .safe, seen + [.owningApp(name: "Code")]),
                item("cache-old", "\(caches)/com.example.OldTool", 54_000_000, .safe, seen + [.owningAppUnknown]),
                item("cache-long", longCache, 18_400_000, .safe, seen + [.owningAppUnknown]),
                item("cache-empty", "\(caches)/com.example.EmptyCache", 0, .safe, seen),
                item("cache-partial", "\(caches)/com.example.PartialCache", 48_000_000, .safe, unreadable: 3, seen),
                item("cache-locked", "\(caches)/com.example.LockedCache", 0, .safe, unreadable: 5, seen)]),
            category("electron-caches", "Electron app caches", "The same cache folder found through a second rule.", .safe, .appRecreates, [
                item("cache-code-dup", "\(caches)/com.microsoft.VSCode", 310_000_000, .safe, seen + [.owningApp(name: "Code")])]),
            category("vscode", "VS Code caches", "Editor caches that VS Code recreates.", .safe, .appRecreates, [],
                     status: .appRunning(app: "Code")),
            category("yarn-cache", "Yarn cache", "Yarn's package download cache.", .safe, .redownload, []),
            category("downloads-old", "Old Downloads", "Files in Downloads not modified or opened for 30+ days.", .review, .trashOnly, [
                item("dl-installer", "\(downloads)/Xcode_26.xip", 3_200_000_000, .review,
                     [.modified(at: day(2026, 4, 9)), .lastOpened(at: day(2026, 5, 2))]),
                item("dl-invoice", "\(downloads)/invoice-march.pdf", 480_000, .review, [.modified(at: day(2026, 3, 31))]),
                item("dl-recovery", "\(downloads)/recovery-codes.txt", 4_096, .review,
                     [.modified(at: day(2026, 6, 12)), .sensitive(reason: "recovery or backup codes")]),
                item("dl-env", "\(downloads)/env.txt", 1_024, .review,
                     [.modified(at: day(2026, 7, 3)), .sensitive(reason: "environment file with secrets")])]),
            category("mail-attachments", "Mail attachments", "Attachments Mail saved to disk.", .review, .trashOnly, []),
            category("trash", "Trash", "Items already in the Trash; emptying it is permanent.", .destructive, .notRecoverable, [
                item("trash-row", "\(home)/.Trash", 15_950_000_000, .destructive, recent)], desktop: .emptyTrash),
            category("docker", "Docker images/build cache", "Docker images and build cache.", .review, .redownload, [
                item("docker-a", "<docker:images>", 12_000_000_000, .review, seen)], desktop: .removeWithTool, prunes: true)]
    }

    func cleanDiscover(_ options: FfiCleanOptions, token: CancellationToken,
                       progress: any ProgressListener) async throws -> FfiDiscovery {
        if stallsScan {
            progress.onProgress(progress: FfiProgress(operation: "scan", completed: 21, total: 29, message: "Old screenshots"))
            while !token.isCancelled() { try await Task.sleep(for: .milliseconds(50)) }
            throw FfiError.Cancelled
        }
        if failsScan { throw FfiError.Busy }
        return FfiDiscovery(discoveryId: "sample", categories: categories())
    }

    /// Mirrors Rust's preview rules for the fixture: a second candidate at a kept path is a duplicate,
    /// a path inside another selected one moves with it, and a folder holding an unselected review item is left out.
    /// Each item takes its category's route in `mode`, and the totals are plain sums (no shared blocks here).
    func cleanPreview(_ candidateIds: [String], mode: FfiDeleteMode) async throws -> FfiPreview {
        let categories = categories()
        let all = categories.flatMap { category in category.candidates.map { (category.id, $0) } }
        let selected = all.filter { candidateIds.contains($0.1.id) }.sorted { ($0.1.path, $0.1.id) < ($1.1.path, $1.1.id) }
        var items: [FfiPreviewItem] = [], excluded: [FfiPreviewExclusion] = []
        for (categoryId, candidate) in selected {
            if let first = items.first(where: { $0.path == candidate.path }) {
                excluded.append(FfiPreviewExclusion(candidateId: candidate.id, path: candidate.path,
                                                    reason: .duplicate(keptCandidateId: first.candidateId)))
                continue
            }
            if let parent = selected.first(where: { $0.1.id != candidate.id && CleanState.contains($0.1.path, candidate.path) && $0.1.path != candidate.path }) {
                excluded.append(FfiPreviewExclusion(candidateId: candidate.id, path: candidate.path,
                                                    reason: .insideSelected(parentCandidateId: parent.1.id)))
                continue
            }
            let inside = all.filter { $0.1.id != candidate.id && $0.1.path != candidate.path && CleanState.contains(candidate.path, $0.1.path) }
            let unselectedReview = inside.filter { $0.1.risk != .safe && !candidateIds.contains($0.1.id) }
            if !unselectedReview.isEmpty {
                excluded.append(FfiPreviewExclusion(candidateId: candidate.id, path: candidate.path,
                                                    reason: .coversUnselectedReview(candidateIds: unselectedReview.map(\.1.id))))
                continue
            }
            let category = categories.first { $0.id == categoryId }!
            items.append(FfiPreviewItem(candidateId: candidate.id, categoryId: categoryId, path: candidate.path,
                                        sizeBytes: candidate.sizeBytes, risk: candidate.risk,
                                        covers: inside.map { FfiCoveredCandidate(candidateId: $0.1.id, path: $0.1.path, risk: $0.1.risk,
                                                                                selected: candidateIds.contains($0.1.id)) },
                                        permanent: CleanState.isPermanent(category, mode: mode), needsAdmin: category.needsAdmin))
        }
        let kept = Set(items.map(\.candidateId))
        let split = HeroFigures.CleanSplit(selecting: all.map(\.1).filter { kept.contains($0.id) }, categories: categories, mode: mode)
        let preview = FfiPreview(previewId: "sample", items: items, excluded: excluded,
                                 bytesSelected: items.reduce(0) { $0 + $1.sizeBytes }, expiresInSeconds: 900,
                                 bytesToFree: split.toFree, bytesToFreeIsUpperBound: split.toFreeIsUpperBound, bytesToTrash: split.toTrash,
                                 bytesRequested: split.requested, bytesNeedingAdmin: split.needingAdmin)
        lastPreview.withLock { $0 = preview }
        return preview
    }

    /// Display data: fixed rules and Rust-shaped guards, no store. No write can reach a real one.
    func cleanProtection() async throws -> FfiProtection {
        let candidates = categories().filter(CleanState.isActionable).flatMap(\.candidates)
        let read = reads.withLock { count -> Int in count += 1; return count }
        switch protection {
        case .rules(let rules):
            return FixtureProtection(rules: rules).reading(candidates: candidates, discoveryId: "sample", location: "Display only")
        case .failsAfterFirstRead where read == 1:
            return FixtureProtection(rules: ReviewFixture.rules()).reading(candidates: candidates, discoveryId: "sample", location: "Display only")
        case .failsAfterFirstRead:
            return FfiProtection(discoveryId: "sample", location: "\(Self.home)/Library/Application Support/Tiny/clean-protection",
                                 status: .unavailable(detail: "the rules file is not readable"))
        }
    }

    func cleanKeep(_ candidateId: String, expectedRevision: UInt64) async throws -> FfiProtection {
        throw FfiError.Unsupported(detail: "the snapshot engine never saves kept paths")
    }

    func cleanUnkeep(_ ruleId: String, expectedRevision: UInt64) async throws -> FfiProtection {
        throw FfiError.Unsupported(detail: "the snapshot engine never removes kept paths")
    }

    func cleanRemove(_ previewId: String, token: CancellationToken,
                     progress: any ProgressListener) async throws -> FfiRemovalReport {
        switch run {
        case .refused: throw FfiError.Unsupported(detail: "the snapshot engine never cleans anything")
        case .report(let report): return report
        case .authenticationCancelled: return Self.cancelled(lastPreview.withLock { $0 })
        case .waitsForAuthentication:
            let preview = lastPreview.withLock { $0 }
            let first = preview?.items.first(where: \.needsAdmin)?.path ?? ""
            progress.onProgress(progress: FfiProgress(operation: "trash", completed: 0, total: UInt64(preview?.items.count ?? 1), message: first))
            while !token.isCancelled() { try await Task.sleep(for: .milliseconds(50)) }
            return Self.cancelled(preview)
        }
    }

    /// What Rust reports when the authentication dialog is cancelled: nothing changed, every item not attempted.
    static func cancelled(_ preview: FfiPreview?) -> FfiRemovalReport {
        let items = preview?.items ?? []
        let results = items.map { FfiRemovalResult(candidateId: $0.candidateId, categoryId: $0.categoryId, path: $0.path,
                                                   sizeBytes: $0.sizeBytes, outcome: .notAttempted) }
        return FfiRemovalReport(results: results, bytesSelected: preview?.bytesSelected ?? 0, bytesFreed: 0, bytesFreedIsUpperBound: false,
                                bytesMovedToTrash: 0, deletedCount: 0, movedCount: 0, failedCount: 0, skippedCount: 0,
                                notAttemptedCount: UInt64(results.count), stopped: .cancelled, bytesRequested: 0,
                                authenticationCancelled: true)
    }
}
#endif
