#if TINY_SNAPSHOTS
import Foundation
import os
import TinyEngine

/// The Projects scenes' data (mock `clean-action/src/mock.js`: `BUSY`, `LONG` and the generated `worst` list): the mock's projects as
/// core's `FfiProject` records and its agent worktrees as core's worktree list, under this Mac's home so the page writes them `~/…`.
/// Nothing is read from this Mac and nothing moves: `DisplayProjectsEngine` answers every call. `busy` is the mock's seventeen projects,
/// `worst` its 1,208 with a 100-character name, terabyte sizes and a worktree on a long branch; `board` the six projects and two
/// worktrees of the board sheet's render ("TinySift — Projects Sheet"); `marked` a project with folders no scan ticks.
enum ProjectsFixture {
    enum Data { case busy, worst, board, marked }

    /// One output folder as the mock writes it: its name under the project, its size in GB and what the scan said of it.
    struct Output {
        let folder: String
        let gigabytes: Double
        var inUseBy: String?
        var unticked: FfiUntickedReason?
    }

    /// One worktree as the mock writes it: id, branch (or the path of a tool-managed one), its folder from the home, size in GB, status.
    struct Worktree {
        let id: String
        let title: String
        let path: String
        let gigabytes: Double
        let status: FfiWorktreeStatus
        /// The agent tool core saw working in it, if any.
        var tool: AgentTool?
    }

    /// One project as the mock writes it.
    struct Project {
        let id: String
        let name: String
        let path: String
        let days: Int
        let outputs: [Output]
        /// `dirty` (uncommitted changes), `nogit` (activity from the manifest alone), `unread` (no git and no activity to read),
        /// `kept:<reason>` (core will not move the output).
        var flag: String?
        var worktrees: [Worktree] = []

        var kept: String? { flag.flatMap { $0.hasPrefix("kept:") ? String($0.dropFirst(5)) : nil } }
    }

    static func home(_ path: String) -> String { path.hasPrefix("~/") ? NSHomeDirectory() + path.dropFirst(1) : path }

    private static func out(_ folder: String, _ gb: Double, inUse: String? = nil, unticked: FfiUntickedReason? = nil) -> Output {
        Output(folder: folder, gigabytes: gb, inUseBy: inUse, unticked: unticked)
    }

    private static func wt(_ id: String, _ title: String, _ path: String, _ gb: Double, _ status: FfiWorktreeStatus,
                           tool: AgentTool? = nil) -> Worktree {
        Worktree(id: id, title: title, path: path, gigabytes: gb, status: status, tool: tool)
    }

    /// The mock's `BUSY`.
    static let busy: [Project] = [
        Project(id: "pay", name: "payments-api", path: "~/Code/payments-api", days: 212, outputs: [out("target", 9.8)]),
        Project(id: "ml", name: "ml-notebooks", path: "~/Projects/ml-notebooks", days: 301, outputs: [out(".venv", 3.4), out("__pycache__", 0.02)]),
        Project(id: "cli", name: "cli-tools", path: "~/Code/cli-tools", days: 9, outputs: [out("target", 4.2)]),
        Project(id: "store", name: "storefront", path: "~/Projects/storefront", days: 0, outputs: [out("node_modules", 1.42), out(".next", 0.61)],
                flag: "dirty", worktrees: [
                    wt("w5", "synara/oslo-checkout", "~/conductor/workspaces/storefront/oslo", 1.38, .lastChange(days: 45)),
                    wt("w6", "synara/lisbon-cart", "~/conductor/workspaces/storefront/lisbon", 0.9, .uncommitted),
                    wt("w7", "synara/ghent-search", "~/conductor/workspaces/storefront/ghent", 0.45, .merged)]),
        Project(id: "core", name: "tinycore", path: "~/Development/tinycore", days: 12, outputs: [out(".build", 1.1), out("node_modules", 0.9)], worktrees: [
            wt("w1", "synara/sync-button", "~/scratch/tinycore/sync-button", 1.2, .uncommitted),
            wt("w2", "synara/marketing", "~/scratch/tinycore/marketing", 1.9, .activeSession),
            wt("w3", "mxrsv/nudibranch", "~/scratch/tinycore/nudibranch", 0.31, .lastChange(days: 37)),
            wt("w4", "synara/old-merged", "~/scratch/tinycore/old-merged", 0.45, .merged),
            wt("w9", "~/.claude/worktrees/is-e65e49", "~/.claude/worktrees/is-e65e49", 2.1, .managed(by: .claudeCode))]),
        Project(id: "shop", name: "mobile-shop", path: "~/Developer/mobile-shop", days: 133, outputs: [out("ios/Pods", 2.1)]),
        Project(id: "vault", name: "solana-vault", path: "~/Code/solana-vault", days: 180, outputs: [out("target/debug", 1.9), out("target/release", 0.7)],
                worktrees: [wt("w8", "agent/audit-fix", "~/scratch/solana-vault/audit-fix", 0.6, .unpushed)]),
        Project(id: "hack", name: "hackathon-2025", path: "~/Projects/hackathon-2025", days: 395, outputs: [out("node_modules", 1.1), out(".next", 0.35)]),
        Project(id: "droid", name: "android-wallet", path: "~/Projects/android-wallet", days: 160, outputs: [out("app/build", 1.3)]),
        Project(id: "vend", name: "vendored-legacy", path: "~/Code/vendored-legacy", days: 420, outputs: [out("node_modules", 0.92)],
                flag: "kept:git tracks files inside node_modules"),
        Project(id: "ds", name: "design-system", path: "~/Projects/design-system", days: 41, outputs: [out("node_modules", 0.954)]),
        Project(id: "scrape", name: "scraper", path: "~/Code/scraper", days: 95, outputs: [out(".venv", 0.82, inUse: "Python")]),
        Project(id: "e2e", name: "e2e-runner", path: "~/Projects/e2e-runner", days: 62, outputs: [out("node_modules", 0.731)]),
        Project(id: "admin", name: "admin-panel", path: "~/Projects/admin-panel", days: 3, outputs: [out("node_modules", 0.612)]),
        Project(id: "blog", name: "blog", path: "~/Documents/blog", days: 118, outputs: [out("node_modules", 0.39), out(".next", 0.12)], flag: "nogit"),
        Project(id: "port", name: "old-portfolio", path: "~/Documents/old-portfolio", days: 740, outputs: [out("node_modules", 0.48), out("dist", 0.03)]),
        Project(id: "docs", name: "docs-site", path: "~/Projects/docs-site", days: 27, outputs: [out("node_modules", 0.27)]),
    ]

    private static let long = "payments-reconciliation-service-monorepo-with-a-very-long-experimental-branch-name-v3-final-copy-2"

    /// The mock's `worst`: a 100-character name with terabyte output and a worktree on a 70-character branch, a 655 GB Rust target, a
    /// kept project whose reason is long, and 1,205 generated ones.
    static let worst: [Project] = [
        Project(id: "long", name: long, path: "~/conductor/workspaces/\(long)/\(long)", days: 1460, outputs: [out("node_modules", 812.4), out(".next", 175.25)],
                worktrees: [wt("wl1", "synara/\(long.prefix(70))", "~/scratch/\(long)/\(long.prefix(50))", 96.4, .lastChange(days: 120)),
                            wt("wl2", "synara/protected-with-a-long-name-too", "~/scratch/\(long)/p", 12.1, .uncommitted)]),
        Project(id: "huge", name: "rust-monorepo", path: "~/Code/rust-monorepo", days: 0, outputs: [out("target", 655.4)], flag: "dirty"),
        Project(id: "keep", name: String(long.prefix(60)), path: "~/Code/\(long)", days: 999, outputs: [out("node_modules", 41.2)],
                flag: "kept:git could not list its tracked files (the Command Line Tools are missing)"),
    ] + (0..<1205).map { index in
        Project(id: "g\(index)", name: "generated-app-\(String(format: "%04d", index + 1))", path: "~/scratch/generated-app-\(index + 1)",
                days: (index * 37) % 900, outputs: [out("node_modules", 0.2 + Double((index * 7919) % 1000) / 400)])
    }

    /// Clean History's runs: two worktrees a minute ago, the Clean before them, and earlier ones; nothing on this Mac.
    static func history(now: Date) -> [FfiCleanRun] {
        func moved(_ name: String, _ gb: Double, _ head: String, ignored: [String] = []) -> FfiMovedWorktree {
            FfiMovedWorktree(path: home("~/Code/winch/.claude/worktrees/\(name)"), repo: "winch", branch: "fix/\(name)", head: head,
                             bytes: UInt64(gb * 1e9), ignored: FfiIgnored(names: ignored, more: 0, unread: nil),
                             trashPath: "/Users/fixture/.Trash/\(name)")
        }
        let at = Int64(now.timeIntervalSince1970)
        let builds = (1...11).map { index in
            FfiCleanRun(at: at - Int64(index) * 86_400, what: .buildOutput(folders: UInt64(index * 3), projects: UInt64(index), bytes: UInt64(index) * 410_000_000))
        }
        return [
            FfiCleanRun(at: at - 60, what: .worktrees(worktrees: [
                moved("tray-icon", 1.1, "91c04de1aa0b1c2d3e4f5061728394a5b6c7d8e9", ignored: [".env", ".env.local"]),
                moved("menu-order", 0.7, "4be17aa0c1d2e3f405162738495a6b7c8d9e0f1a")])),
            FfiCleanRun(at: at - 120, what: .buildOutput(folders: 17, projects: 6, bytes: 2_500_000_000)),
        ] + builds
    }

    /// A sleeping project with one folder a scan ticks and one for each reason it does not.
    static let marked: [Project] = [
        Project(id: "shop", name: "shop-web", path: "~/Code/shop-web", days: 150, outputs: [
            out(".next", 0.81), out("node_modules", 0.64, unticked: .editedInside), out(".venv", 0.52, unticked: .hardToRestore),
            out("dist", 0.09, unticked: .jobMayNeedIt)]),
        Project(id: "api", name: "old-api", path: "~/Code/old-api", days: 12, outputs: [out("node_modules", 0.72)]),
    ]

    static let board: [Project] = [
        Project(id: "ios", name: "ios-app", path: "~/Code/ios-app", days: 150, outputs: [out("DerivedData", 3.1), out("Pods", 1.5)]),
        Project(id: "tiny", name: "tinysift-core", path: "~/Code/tinysift-core", days: 0, outputs: [out("target", 2.0)], worktrees: [
            wt("b1", "fix-scan-ring", "~/Code/tinysift-core/.claude/worktrees/fix-scan-ring", 1.2, .merged, tool: .claudeCode),
            wt("b2", "~/.codex/worktrees/board-tiles", "~/.codex/worktrees/board-tiles", 0.9, .managed(by: .codex)),
            wt("b3", "board-layout", "~/Code/tinysift-core/.claude/worktrees/board-layout", 3.4, .appOpen(name: "TinySift RC3"), tool: .claudeCode),
            wt("b4", "disk-figures", "~/Code/tinysift-core/.claude/worktrees/disk-figures", 0.6, .usedRecently(days: 0), tool: .claudeCode)]),
        Project(id: "mlp", name: "ml-playground", path: "~/Code/ml-playground", days: 120, outputs: [out(".venv", 2.84), out("__pycache__", 0.06)]),
        Project(id: "land", name: "landing-2024", path: "~/Code/landing-2024", days: 365, outputs: [out("node_modules", 1.45), out(".next", 0.35)]),
        Project(id: "blg", name: "blog", path: "~/Code/blog", days: 2, outputs: [out("node_modules", 1.4)]),
        Project(id: "scr", name: "scripts", path: "~/Code/scripts", days: 0, outputs: [out("node_modules", 0.64)], flag: "unread"),
    ]

    static func projects(_ data: Data) -> [Project] {
        switch data {
        case .busy: busy
        case .worst: worst
        case .board: board
        case .marked: marked
        }
    }

    static let sleepDays = 90

    /// The Clean category a folder belongs to (core's `PROJECT_CATEGORIES`), by what the mock's row tile calls its ecosystem.
    static func category(of folder: String) -> String {
        switch ProjectsModel.eco(of: folder) {
        case .js: "node-modules"
        case .rust: "rust-targets"
        case .python: "python-caches"
        case .apple: "xcode-derived"
        case .gradle, .other: "build-folders"
        }
    }

    static func bytes(_ gigabytes: Double) -> UInt64 { UInt64((gigabytes * 1e9).rounded()) }

    private static func candidateID(_ project: Project, _ index: Int) -> String { "\(project.id)-\(index)" }

    static func record(_ project: Project, now: Date) -> FfiProject {
        let root = home(project.path)
        let kept = project.kept
        let outputs = project.outputs.enumerated().map { index, output in
            FfiProjectOutput(candidateId: kept == nil ? candidateID(project, index) : nil, path: "\(root)/\(output.folder)", kind: output.folder,
                             sizeBytes: bytes(output.gigabytes), keptReason: kept, inUseBy: output.inUseBy, unticked: output.unticked)
        }
        let unproven = project.flag == "nogit" || project.flag == "unread"
        let source: FfiActivitySource = project.flag == "dirty" ? .uncommitted : unproven ? .manifest : .commit
        return FfiProject(root: root, name: project.name, gitRoot: unproven ? nil : root, outputs: outputs,
                          totalBytes: kept == nil ? outputs.reduce(0) { $0 + $1.sizeBytes } : 0,
                          lastActivityAt: project.flag == "unread" ? nil : Int64(now.timeIntervalSince1970) - Int64(project.days) * 86_400,
                          activitySource: source, sleeping: project.days >= sleepDays && project.flag != "dirty", activityProven: !unproven,
                          linkedWorktree: false)
    }

    /// The clean candidates of every non-kept folder, by category, as a scan of the five project categories finds them.
    static func categories(_ data: Data) -> [FfiCleanCategory] {
        var byCategory: [String: [FfiCleanCandidate]] = [:]
        for project in projects(data) where project.kept == nil {
            let sleeping = project.days >= sleepDays && project.flag != "dirty"
            for (index, output) in project.outputs.enumerated() {
                byCategory[category(of: output.folder), default: []].append(
                    DisplayCleanEngine.item(candidateID(project, index), "\(home(project.path))/\(output.folder)", bytes(output.gigabytes),
                                            sleeping && project.flag != "nogit" ? .safe : .review, []))
            }
        }
        return ProjectsPageSwitch.categoryIDs.compactMap { id in
            byCategory[id].map {
                DisplayCleanEngine.category(id, id, "Folders inside projects.", .review, .rebuild(command: "a build"), $0)
            }
        }
    }

    /// The agent worktree list core would give for these projects: each repo's git directory is its project's `.git`.
    static func worktreeList(_ data: Data) -> FfiWorktreeList {
        FfiWorktreeList(gitMissing: nil, repos: projects(data).filter { !$0.worktrees.isEmpty }.map { project in
            FfiWorktreeRepo(name: project.name, gitDir: "\(home(project.path))/.git", worktrees: project.worktrees.map { worktree in
                FfiWorktree(path: home(worktree.path), branch: worktree.title.hasPrefix("~/") ? nil : worktree.title,
                            head: "3f9c2e1aa0b1c2d3e4f5", status: worktree.status, tool: worktree.tool?.rawValue, bytes: bytes(worktree.gigabytes))
            })
        })
    }

    /// The path of a mock worktree id.
    static func worktreePath(_ id: String, _ data: Data = .busy) -> String? {
        projects(data).flatMap(\.worktrees).first { $0.id == id }.map { home($0.path) }
    }

    /// The project root of a mock project id.
    static func root(_ id: String, _ data: Data = .busy) -> String? {
        projects(data).first { $0.id == id }.map { home($0.path) }
    }
}

/// Answers the Projects page from the fixture: a scan returns the fixture's categories at once (or waits, for the scanning scene), the
/// grouping returns its projects, a preview lists what was asked for, and no run or move ever happens.
struct DisplayProjectsEngine: CleanEngine, WorktreeEngine {
    let data: ProjectsFixture.Data
    /// The scan finds nothing: the page says `No projects found`.
    var empty = false
    /// The scan reports its places, then waits until it is cancelled.
    var stallsScan = false
    /// The grouping fails: the Projects sheet says it could not read the projects.
    var failsGrouping = false
    private let preview = OSAllocatedUnfairLock<FfiPreview?>(initialState: nil)

    init(data: ProjectsFixture.Data, empty: Bool = false, stallsScan: Bool = false, failsGrouping: Bool = false) {
        self.data = data
        self.empty = empty
        self.stallsScan = stallsScan
        self.failsGrouping = failsGrouping
    }

    func cleanDiscover(_ options: FfiCleanOptions, token: CancellationToken, progress: any ProgressListener) async throws -> FfiDiscovery {
        if stallsScan {
            progress.onProgress(progress: FfiProgress(operation: "scan", completed: 2, total: 5, message: "fixture", foundBytes: 12_400_000_000,
                                                      category: nil, currentCategory: "node-modules"))
            while !token.isCancelled() { try await Task.sleep(for: .milliseconds(50)) }
            throw FfiError.Cancelled
        }
        return FfiDiscovery(discoveryId: "projects", categories: empty ? [] : ProjectsFixture.categories(data))
    }

    func cleanProjects(token: CancellationToken) async throws -> [FfiProject] {
        if failsGrouping { throw FfiError.Unsupported(detail: "git did not answer") }
        return empty ? [] : ProjectsFixture.projects(data).map { ProjectsFixture.record($0, now: Date()) }
    }

    func cleanPreview(_ candidateIds: [String], mode: FfiDeleteMode) async throws -> FfiPreview {
        let wanted = Set(candidateIds)
        let items = ProjectsFixture.categories(data).flatMap { category in
            category.candidates.filter { wanted.contains($0.id) }.map {
                FfiPreviewItem(candidateId: $0.id, categoryId: category.id, path: $0.path, sizeBytes: $0.sizeBytes, risk: $0.risk, covers: [],
                               permanent: CleanState.isPermanent(category, mode: mode), needsAdmin: false)
            }
        }
        let freed = items.filter(\.permanent).reduce(0) { $0 + $1.sizeBytes }
        let total = items.reduce(0) { $0 + $1.sizeBytes }
        let built = FfiPreview(previewId: "projects", items: items, excluded: [], bytesSelected: total, expiresInSeconds: 900, bytesToFree: freed,
                               bytesToFreeIsUpperBound: false, bytesToTrash: total - freed, bytesRequested: 0, bytesNeedingAdmin: 0)
        preview.withLock { $0 = built }
        return built
    }

    func cleanProtection() async throws -> FfiProtection {
        let candidates = ProjectsFixture.categories(data).flatMap(\.candidates)
        return FixtureProtection(rules: []).reading(candidates: candidates, discoveryId: "projects", location: "Display only")
    }

    func cleanKeep(_ candidateId: String, expectedRevision: UInt64) async throws -> FfiProtection {
        throw FfiError.Unsupported(detail: "the snapshot engine never saves kept paths")
    }

    func cleanUnkeep(_ ruleId: String, expectedRevision: UInt64) async throws -> FfiProtection {
        throw FfiError.Unsupported(detail: "the snapshot engine never removes kept paths")
    }

    func cleanRemove(_ previewId: String, token: CancellationToken, progress: any ProgressListener) async throws -> FfiRemovalReport {
        throw FfiError.Unsupported(detail: "the snapshot engine never removes anything")
    }

    func worktreeRemember(_ sessions: [FfiAgentProcess]) async {}

    func worktreeList(_ sessions: [FfiAgentProcess]) async throws -> FfiWorktreeList {
        empty ? FfiWorktreeList(gitMissing: nil, repos: []) : ProjectsFixture.worktreeList(data)
    }

    func worktreeSizes() async -> [FfiWorktreeSize] { [] }

    func worktreeIgnored(_ paths: [String]) async -> [FfiWorktreeIgnored] {
        paths.map { FfiWorktreeIgnored(path: $0, ignored: FfiIgnored(names: [".env", ".env.local"], more: 0, unread: nil)) }
    }

    func cleanHistory() async throws -> [FfiCleanRun] { ProjectsFixture.history(now: Date()) }

    func cleanHistoryAddBuildOutput(folders: UInt64, projects: UInt64, bytes: UInt64) async {}

    func worktreeMove(_ items: [FfiWorktreeMoveItem], sessions: [FfiAgentProcess], token: CancellationToken,
                      progress: any ProgressListener) async throws -> FfiWorktreeMoveReport {
        throw FfiError.Unsupported(detail: "the snapshot engine never moves a worktree")
    }
}

extension ProjectsFixture {
    /// A Clean of 24 caches the app was closed in the middle of: the first nine are gone.
    static func interrupted() -> [InterruptedRuns.Section] {
        let names = ["Homebrew", "com.spotify.client", "pip", "Google", "ms-playwright", "go-build", "typescript", "Yarn"]
        let items = (0..<24).map { index in
            PlannedRemoval(path: "/Users/fixture/Library/Caches/\(names[index % names.count])\(index < names.count ? "" : "-\(index)")",
                           bytes: UInt64(24 - index) * 180_000_000, toTrash: false)
        }
        let run = InFlightMarker.Entry(id: UUID(), summary: "Clean 24 items (54 GB)", items: items)
        let gone = Set(items.prefix(9).map(\.path))
        return InterruptedRuns.sections([run], home: "/Users/fixture") { !gone.contains($0) }
    }
}
#endif
