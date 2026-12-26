#if TINY_SNAPSHOTS
import Foundation
import os
import TinyEngine

/// Display-only engine for the `clean-cards-live-*` scenes: the categories of the three card screens as a developer's Mac
/// might hold them, answered the way core answers a scoped scan (only the IDs asked for, in a fixed provider order, a place
/// that is absent simply not returned). The scenes drive a real `CleanState` and the real screen through it; nothing is read
/// from the Mac and nothing is ever removed.
struct CleanCardsLiveEngine: CleanEngine {
    /// For the `*-cleaning` scenes: a run names this many items, one progress event each, then waits for Stop, so a render catches it
    /// mid-run. Zero is every other scene's engine, which never cleans anything.
    var runsNamingItems = 0
    /// What a scan finds: this developer's Mac by default, or one of `SmartCleanFixture`'s Macs.
    var found: [FfiCleanCategory] = Self.categories
    private let lastPreview = OSAllocatedUnfairLock<FfiPreview?>(initialState: nil)

    private static let mb: UInt64 = 1_000_000
    private static let home = ReviewFixture.home

    private typealias Engine = DisplayCleanEngine

    private static func item(_ id: String, _ path: String, _ megabytes: UInt64, _ risk: FfiRisk = .safe, upperBound: Bool = false,
                             _ evidence: [FfiEvidence] = []) -> FfiCleanCandidate {
        Engine.item(id, path.hasPrefix("/") ? path : "\(home)/\(path)", megabytes * mb, risk, upperBound: upperBound, evidence)
    }

    static let categories: [FfiCleanCategory] = {
        let seen: [FfiEvidence] = [.modified(at: Engine.day(2026, 9, 30))]
        let projects = { (id: String, folder: String, megabytes: [UInt64], names: [String]) in
            names.enumerated().map { index, name in
                item("\(id)-\(index)", "Developer/\(name)/\(folder)", megabytes[index], index == 0 ? .safe : .review,
                     [.manifestModified(file: "manifest", at: Engine.day(2026, 9 - index, 12)), .lastCommit(at: Engine.day(2026, 9 - index, 14))])
            }
        }
        var denied = Engine.category("font-quicklook-caches", "Font caches", "Sample", .safe, .appRecreates, [])
        denied.unreadable = [FfiUnreadablePath(path: "\(home)/Library/Caches/com.apple.FontRegistry", entries: 2, detail: "Operation not permitted")]
        return [
            Engine.category("user-logs", "User logs", "Sample", .safe, .appRecreates, [
                item("log-0", "Library/Logs/JetBrains", 120, .safe, seen), item("log-1", "Library/Logs/Claude", 42, .safe, seen)]),
            Engine.category("user-caches", "App caches", "Sample", .safe, .appRecreates, [
                item("uc-0", "Library/Caches/com.spotify.client", 1_240, .safe, seen), item("uc-1", "Library/Caches/com.microsoft.VSCode", 410, .safe, seen),
                item("uc-2", "Library/Caches/com.figma.Desktop", 760, .safe, seen), item("uc-3", "Library/Caches/com.example.OldTool", 54, .safe, seen)]),
            Engine.category("browser-caches", "Browser caches", "Sample", .safe, .appRecreates, [], status: .appRunning(app: "Google Chrome")),
            Engine.category("chat-caches", "Chat apps", "Sample", .safe, .appRecreates, [
                item("chat-0", "Library/Application Support/Slack/Cache", 640, .safe, seen), item("chat-1", "Library/Application Support/discord/Cache", 380, .safe, seen)]),
            Engine.category("crash-reports", "Crash reports", "Sample", .safe, .appRecreates, [
                item("crash-0", "Library/Logs/DiagnosticReports/Retired", 18, .safe, seen)]),
            denied,
            Engine.category("quarantine", "Quarantine events", "Sample", .review, .notRecoverable, [
                item("q-0", "Library/Preferences/com.apple.LaunchServices.QuarantineEventsV2", 4, .review, seen)]),
            Engine.category("cargo", "Cargo", "Sample", .safe, .redownload, [
                item("cargo-0", ".cargo/registry", 3_100, .safe, seen), item("cargo-1", ".cargo/git", 320, .safe, seen)]),
            Engine.category("npm", "npm", "Sample", .safe, .redownload, [item("npm-0", ".npm/_cacache", 1_840, .safe, seen)]),
            Engine.category("pnpm", "pnpm", "Sample", .safe, .redownload, [item("pnpm-0", "Library/pnpm/store/v11", 2_900, .safe, seen)]),
            Engine.category("go-cache", "Go", "Sample", .safe, .redownload, [item("go-0", "Library/Caches/go-build", 710, .safe, seen)]),
            Engine.category("gradle-maven", "Gradle & Maven", "Sample", .safe, .redownload, [
                item("gm-0", ".gradle/caches", 4_300, .safe, seen), item("gm-1", ".m2/repository", 520, .safe, seen)]),
            Engine.category("node-modules", "node_modules", "Sample", .review, .rebuild(command: "npm install"),
                            projects("nm", "node_modules", [820, 1_200, 610, 540, 380, 290], ["app-ui", "shop-admin", "docs-site", "old-dashboard", "chat-ui", "api-gateway"])),
            Engine.category("rust-targets", "Rust target", "Sample", .review, .rebuild(command: "cargo build"),
                            projects("rt", "target", [2_100, 640, 4_060], ["old-parser", "scratch-cli", "tinysift-core"])),
            Engine.category("python-caches", "Python caches & virtualenvs", "Sample", .review, .rebuild(command: "python -m venv .venv"),
                            projects("py", ".venv", [1_400, 820, 600], ["ml-notes", "scraper", "dataset-tools"])),
            Engine.category("vscode", "VS Code", "Sample", .safe, .appRecreates, [], status: .appRunning(app: "VS Code")),
            Engine.category("jetbrains", "JetBrains", "Sample", .safe, .appRecreates, [item("jb-0", "Library/Caches/JetBrains", 1_930, .safe, seen)]),
            Engine.category("xcode-derived", "DerivedData", "Sample", .safe, .rebuild(command: "Xcode build"), [
                item("dd-0", "Library/Developer/Xcode/DerivedData/App-aaa", 3_400, .safe, seen), item("dd-1", "Library/Developer/Xcode/DerivedData/Kit-bbb", 2_300, .safe, seen)]),
            Engine.category("xcode-archives", "Archives", "Sample", .review, .trashOnly, [
                item("ar-0", "Library/Developer/Xcode/Archives/2026-03", 1_300, .review, seen), item("ar-1", "Library/Developer/Xcode/Archives/2026-06", 1_000, .review, seen)]),
            Engine.category("ios-simulators", "Simulator caches", "Sample", .safe, .appRecreates, [item("sim-0", "Library/Developer/CoreSimulator/Caches", 3_100, .safe, seen)]),
            Engine.category("system-simulator-caches", "System simulator caches", "Sample", .safe, .appRecreates,
                            [item("ssc-0", "/Library/Developer/CoreSimulator/Caches/dyld", 13_670, .safe, seen)], desktop: .reportOnly(reason: .needsAdministrator)),
            Engine.category("simulator-runtimes", "Simulator runtimes", "Sample", .review, .redownload, [
                item("rt-ios", "<simulator-runtime:1>", 8_420, .review, [.simulatorRuntime(identifier: "com.apple.CoreSimulator.SimRuntime.iOS-26-0", version: "26.0.1", build: "23A8464")])],
                            desktop: .requestRemoval),
            Engine.category("simulator-runtime-images", "Simulator runtime images", "Sample", .review, .redownload, [
                item("img-tv", "<simulator-runtime:2>", 3_900, .review, [.simulatorRuntime(identifier: "com.apple.CoreSimulator.SimRuntime.tvOS-26-0", version: "26.0", build: "23J352")])],
                            desktop: .reportOnly(reason: .xcodeNotInstalled)),
            Engine.category("huggingface", "Hugging Face", "Sample", .review, .redownload, [
                item("hf-0", ".cache/huggingface/hub/models--meta-llama", 7_400, .review, upperBound: true, seen), item("hf-1", ".cache/huggingface/hub/models--bert", 2_430, .review, seen)]),
            Engine.category("puppeteer", "Puppeteer", "Sample", .safe, .redownload, [item("pp-0", ".cache/puppeteer", 600, .safe, seen)]),
            Engine.category("android-sdk", "Android SDK", "Sample", .safe, .redownload, [item("and-0", "Library/Android/sdk/system-images", 2_080, .safe, seen)]),
            Engine.category("downloads-old", "Old Downloads", "Sample", .review, .trashOnly, [
                item("dl-0", "Downloads/Xcode_26.xip", 3_200, .review, [.modified(at: Engine.day(2026, 4, 9)), .lastOpened(at: Engine.day(2026, 5, 2))]),
                item("dl-1", "Downloads/invoice-march.pdf", 1, .review, [.modified(at: Engine.day(2026, 3, 31))]),
                item("dl-2", "Downloads/recovery-codes.txt", 1, .review, [.modified(at: Engine.day(2026, 6, 12)), .sensitive(reason: "recovery or backup codes")])]),
            Engine.category("screenshots-old", "Old Screenshots", "Sample", .review, .trashOnly, [
                item("sh-0", "Desktop/Screenshot 2026-06-01.png", 6, .review, [.modified(at: Engine.day(2026, 6, 1))]),
                item("sh-1", "Desktop/Screenshot 2026-06-02.png", 4, .review, [.modified(at: Engine.day(2026, 6, 2))])]),
            Engine.category("trash", "Trash", "Sample", .destructive, .notRecoverable, [item("trash-0", ".Trash", 15_950, .destructive, seen)], desktop: .emptyTrash),
        ]
    }()

    func cleanDiscover(_ options: FfiCleanOptions, token: CancellationToken, progress: any ProgressListener) async throws -> FfiDiscovery {
        let asked = Set(options.categories)
        return FfiDiscovery(discoveryId: "live", categories: found.filter { asked.isEmpty || asked.contains($0.id) })
    }

    func cleanPreview(_ candidateIds: [String], mode: FfiDeleteMode) async throws -> FfiPreview {
        let all = found.flatMap { category in category.candidates.map { (category, $0) } }
        let wanted = Set(candidateIds)  // a Set: the worst-case scenes preview 48,213 items
        let picked = all.filter { wanted.contains($0.1.id) }
        let items = picked.map { category, candidate in
            FfiPreviewItem(candidateId: candidate.id, categoryId: category.id, path: candidate.path, sizeBytes: candidate.sizeBytes, risk: candidate.risk,
                           covers: [], permanent: CleanState.isPermanent(candidate, in: category, mode: mode), needsAdmin: category.needsAdmin,
                           canSkipTrash: Self.skipsTrash.contains(category.id) && !candidate.evidence.contains(where: \.isPrivateLooking))
        }
        let split = HeroFigures.CleanSplit(selecting: picked.map(\.1), categories: found, mode: mode)
        let preview = FfiPreview(previewId: "live", items: items, excluded: [], bytesSelected: items.reduce(0) { $0 + $1.sizeBytes }, expiresInSeconds: 900,
                          bytesToFree: split.toFree, bytesToFreeIsUpperBound: split.toFreeIsUpperBound, bytesToTrash: split.toTrash,
                          bytesRequested: split.requested, bytesNeedingAdmin: split.needingAdmin)
        lastPreview.withLock { $0 = preview }
        return preview
    }

    /// Core's `may_skip_trash` for the sample's categories. Core also refuses a folder; no scene that offers the box ticks one of these.
    private static let skipsTrash: Set<String> = ["downloads-old", "screenshots-old", "mail-attachments"]

    func cleanProtection() async throws -> FfiProtection {
        FixtureProtection(rules: []).reading(candidates: found.filter(CleanState.isActionable).flatMap(\.candidates), discoveryId: "live",
                                             location: "Display only")
    }

    func cleanKeep(_ candidateId: String, expectedRevision: UInt64) async throws -> FfiProtection {
        throw FfiError.Unsupported(detail: "the snapshot engine never saves kept paths")
    }

    func cleanUnkeep(_ ruleId: String, expectedRevision: UInt64) async throws -> FfiProtection {
        throw FfiError.Unsupported(detail: "the snapshot engine never removes kept paths")
    }

    func cleanRemove(_ previewId: String, token: CancellationToken, progress: any ProgressListener) async throws -> FfiRemovalReport {
        guard runsNamingItems > 0, let preview = lastPreview.withLock({ $0 }) else {
            throw FfiError.Unsupported(detail: "the snapshot engine never cleans anything")
        }
        for (step, item) in preview.items.prefix(runsNamingItems).enumerated() {
            progress.onProgress(progress: FfiProgress(operation: "trash", completed: UInt64(step), total: UInt64(preview.items.count), message: item.path))
        }
        while !token.isCancelled() { try await Task.sleep(for: .milliseconds(50)) }
        let results = preview.items.map {
            FfiRemovalResult(candidateId: $0.candidateId, categoryId: $0.categoryId, path: $0.path, sizeBytes: $0.sizeBytes, outcome: .notAttempted)
        }
        return FfiRemovalReport(results: results, bytesSelected: preview.bytesSelected, bytesFreed: 0, bytesFreedIsUpperBound: false, bytesMovedToTrash: 0,
                                deletedCount: 0, movedCount: 0, failedCount: 0, skippedCount: 0, notAttemptedCount: UInt64(results.count),
                                stopped: .cancelled, bytesRequested: 0, authenticationCancelled: false)
    }
}

extension FfiEvidence {
    fileprivate var isPrivateLooking: Bool { if case .sensitive = self { true } else { false } }
}
#endif
