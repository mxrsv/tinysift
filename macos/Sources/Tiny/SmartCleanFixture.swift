#if TINY_SNAPSHOTS
import Foundation
import TinyEngine

/// The two Macs of the approved mock (`DATA.mine` and `DATA.busy`) as core would
/// report them, for the `smart-clean-mine` and `smart-clean-busy` scenes. Where the mock and the spec differ the spec wins: Docker
/// is not on Smart Clean (it has its own page), and the selection is what the real
/// rules start with (SL6), so the partial cards come from the logic, not from this file. Homebrew and Bun carry the figures their
/// dry runs gave on the owner's Mac on 2026-11-06.
enum SmartCleanFixture {
    private typealias Engine = DisplayCleanEngine
    private static let mb: UInt64 = 1_000_000
    private static let home = ReviewFixture.home
    private static let seen: [FfiEvidence] = [.modified(at: Engine.day(2026, 10, 30))]

    private static func item(_ id: String, _ path: String, _ megabytes: UInt64, _ risk: FfiRisk = .safe, _ evidence: [FfiEvidence]? = nil) -> FfiCleanCandidate {
        Engine.item(id, path.hasPrefix("/") || path.hasPrefix("<") ? path : "\(home)/\(path)", megabytes * mb, risk, evidence ?? seen)
    }

    private static func empty(_ ids: [String]) -> [FfiCleanCategory] {
        ids.map { Engine.category($0, $0, "Sample", .safe, .appRecreates, []) }
    }

    private static let runtimeImages = Engine.category(
        "simulator-runtime-images", "Simulator runtime images", "Sample", .review, .redownload,
        [item("img-ios", "<simulator-runtime:1>", 20_830, .review, [.simulatorRuntime(identifier: "com.apple.CoreSimulator.SimRuntime.iOS-26-0", version: "26.0", build: "23A343")])],
        desktop: .reportOnly(reason: .xcodeNotInstalled))
    private static let dyld = Engine.category(
        "system-simulator-caches", "System simulator caches", "Sample", .safe, .appRecreates,
        [item("dyld", "/Library/Developer/CoreSimulator/Caches/dyld", 12_730)], desktop: .reportOnly(reason: .needsAdministrator))

    /// The owner's Mac on 2026-11-06: 3.6 GB TinySift can remove, 33.6 GB only Xcode or an administrator can.
    static let mine: [FfiCleanCategory] = [
        Engine.category("npm", "npm", "Sample", .safe, .redownload, [item("npm-0", ".npm/_cacache", 1_210)]),
        Engine.category("yarn", "Yarn", "Sample", .safe, .redownload, [item("yarn-0", "Library/Caches/Yarn", 880)]),
        Engine.category("cargo", "Cargo", "Sample", .safe, .redownload, [item("cargo-0", ".cargo/registry", 410)]),
        Engine.category("go-cache", "Go", "Sample", .safe, .redownload, [item("go-0", "Library/Caches/go-build", 90)]),
        Engine.category("codex-releases", "Codex old versions", "Sample", .review, .redownload, [item("codex-0", ".codex/releases/0.41", 680, .review)]),
        Engine.category("downloads-old", "Old Downloads", "Sample", .review, .trashOnly, [item("dl-0", "Downloads/Archive.zip", 410, .review)]),
        Engine.category("chat-caches", "Chat apps", "Sample", .safe, .appRecreates, [
            item("chat-0", "Library/Application Support/Slack/Cache", 220), item("chat-1", "Library/Application Support/discord/Cache", 90)]),
        Engine.category("user-caches", "App caches", "Sample", .safe, .appRecreates, [item("uc-0", "Library/Caches/com.example.Tool", 20)]),
        Engine.category("user-logs", "User logs", "Sample", .safe, .appRecreates, [item("log-0", "Library/Logs/Claude", 10)]),
        Engine.category("homebrew", "Homebrew cleanup", "Sample", .review, .redownload, [item("brew-0", "<homebrew:cleanup>", 327, .review)],
                        desktop: .removeWithTool),
        Engine.category("bun-cache", "Bun cache", "Sample", .review, .redownload, [item("bun-0", ".bun/install/cache", 314, .review)], prunes: true),
        runtimeImages, dyld,
        // VS Code was open during the scan, so Editors is skipped (SL4a).
        Engine.category("vscode", "VS Code", "Sample", .safe, .appRecreates, [], status: .appRunning(app: "Code")),
    ] + empty(["browser-caches", "font-quicklook-caches", "node-modules", "rust-targets", "build-folders", "python-caches", "xcode-derived",
               "xcode-previews", "jetbrains", "android-sdk", "screenshots-old", "mail-attachments", "trash", "quarantine"])

    private static func projects(_ id: String, _ folder: String, _ megabytes: [UInt64], idle: Int) -> [FfiCleanCandidate] {
        megabytes.enumerated().map { index, size in
            let old = index < idle
            return item("\(id)-\(index)", "Developer/project-\(index)/\(folder)", size, old ? .safe : .review,
                        [.manifestModified(file: "package.json", at: Engine.day(2026, old ? 8 : 11, old ? 2 : 5))])
        }
    }

    /// A busy developer's Mac: every card has something, Project Output starts partial (idle projects only), AI & Automation and
    /// Xcode & Simulators start partial (Puppeteer, DerivedData and simulator caches rebuild themselves).
    static let busy: [FfiCleanCategory] = [
        Engine.category("xcode-derived", "DerivedData", "Sample", .safe, .rebuild(command: "Xcode build"), [item("dd-0", "Library/Developer/Xcode/DerivedData", 8_000)]),
        Engine.category("ios-simulators", "Simulator caches", "Sample", .safe, .appRecreates, [item("sim-0", "Library/Developer/CoreSimulator/Caches", 3_100)]),
        Engine.category("xcode-archives", "Archives", "Sample", .review, .trashOnly, [item("ar-0", "Library/Developer/Xcode/Archives", 4_100, .review)]),
        Engine.category("xcode-devicesupport", "Device support", "Sample", .review, .redownload, [
            item("ds-0", "Library/Developer/Xcode/iOS DeviceSupport", 4_300, .review)]),
        Engine.category("trash", "Trash", "Sample", .destructive, .notRecoverable, [item("trash-0", ".Trash", 15_900, .destructive)], desktop: .emptyTrash),
        Engine.category("cargo", "Cargo", "Sample", .safe, .redownload, [item("cargo-0", ".cargo/registry", 4_200)]),
        Engine.category("npm", "npm", "Sample", .safe, .redownload, [item("npm-0", ".npm/_cacache", 3_500)]),
        Engine.category("gradle-maven", "Gradle & Maven", "Sample", .safe, .redownload, [item("gm-0", ".gradle/caches", 6_000)]),
        Engine.category("huggingface", "Hugging Face models", "Sample", .review, .redownload, [
            item("hf-0", ".cache/huggingface/hub/models--meta-llama--Llama-3.1-8B-Instruct", 6_100, .review),
            item("hf-1", ".cache/huggingface/hub/models--google-bert--bert-base-uncased", 1_300, .review)]),
        Engine.category("lmstudio-models", "LM Studio models", "Sample", .review, .redownload, [
            item("lm-0", ".lmstudio/models/lmstudio-community/Qwen3-8B-GGUF", 5_000, .review),
            item("lm-1", ".lmstudio/models/google/gemma-3-4b-it-GGUF", 2_400, .review)]),
        Engine.category("ollama-models", "Ollama models", "Sample", .review, .redownload, [
            item("ol-0", ".ollama/models/manifests/registry.ollama.ai/library/llama3.2/latest", 2_000, .review)],
                        desktop: .reportOnly(reason: .notPerPathTrash)),
        Engine.category("puppeteer", "Puppeteer", "Sample", .safe, .redownload, [item("pp-0", ".cache/puppeteer", 600)]),
        Engine.category("node-modules", "node_modules", "Sample", .review, .rebuild(command: "npm install"),
                        projects("nm", "node_modules", [1_700, 1_400, 3_600, 2_600], idle: 2)),
        // mxrsv/tinysift#32: a cache folder no app claims goes to the Trash even when Clean deletes the others for good.
        Engine.category("user-caches", "App caches", "Sample", .safe, .appRecreates, [
            item("uc-0", "Library/Caches/com.spotify.client", 4_100, .safe, seen + [.owningApp(name: "Spotify")]),
            item("uc-1", "Library/Caches/com.figma.Desktop", 2_700, .safe, seen + [.owningApp(name: "Figma")]),
            item("uc-2", "Library/Caches/com.example.RetiredTool", 380, .safe, seen + [.owningAppUnknown])]),
        Engine.category("homebrew", "Homebrew cleanup", "Sample", .review, .redownload, [item("brew-0", "<homebrew:cleanup>", 2_300, .review)],
                        desktop: .removeWithTool),
        Engine.category("xcode-previews", "Xcode Previews", "Sample", .safe, .appRecreates, [item("prev-0", "Library/Developer/Xcode/UserData/Previews", 2_900)]),
        Engine.category("downloads-old", "Old Downloads", "Sample", .review, .trashOnly, [item("dl-0", "Downloads/Xcode_26.xip", 3_200, .review)]),
        Engine.category("browser-caches", "Browser caches", "Sample", .safe, .appRecreates, [item("br-0", "Library/Caches/Google/Chrome", 2_400)]),
        Engine.category("android-sdk", "Android SDK", "Sample", .safe, .redownload, [item("and-0", "Library/Android/sdk/system-images", 2_100)]),
        Engine.category("vscode", "VS Code", "Sample", .safe, .appRecreates, [item("vs-0", "Library/Application Support/Code/Cache", 1_900)]),
        Engine.category("chat-caches", "Chat apps", "Sample", .safe, .appRecreates, [item("chat-0", "Library/Application Support/Slack/Cache", 1_600)]),
        Engine.category("user-logs", "User logs", "Sample", .safe, .appRecreates, [item("log-0", "Library/Logs/JetBrains", 940)]),
        Engine.category("mail-attachments", "Mail attachments", "Sample", .review, .trashOnly, [item("mail-0", "Library/Mail Downloads", 620, .review)]),
        Engine.category("font-quicklook-caches", "Font caches", "Sample", .safe, .appRecreates, [item("font-0", "Library/Caches/com.apple.QuickLook.thumbnailcache", 310)]),
        Engine.category("screenshots-old", "Old Screenshots", "Sample", .review, .trashOnly, [item("sh-0", "Desktop/Screenshot 2026-06-01.png", 10, .review)]),
        // Clean coverage wave A, at about the sizes the owner's Mac showed on 2026-11-29.
        Engine.category("electron-app-caches", "App caches (Electron)", "Sample", .review, .appRecreates, [
            item("ea-0", "Library/Application Support/Cursor/CachedData", 700, .review, seen + [.owningApp(name: "Cursor")]),
            item("ea-1", "Library/Application Support/Notion Calendar/Code Cache", 210, .review, seen + [.owningApp(name: "Notion Calendar")])]),
        Engine.category("browser-profiles", "Browser GPU and shader caches", "Sample", .review, .appRecreates, [
            item("bp-0", "Library/Application Support/Google/Chrome/Default/GrShaderCache", 180, .review)]),
        Engine.category("agent-logs", "Coding agent logs", "Sample", .safe, .appRecreates, [item("al-0", ".claude/debug", 40)]),
        Engine.category("xcode-caches", "Xcode documentation and test devices", "Sample", .review, .redownload, [
            item("xcc-0", "Library/Developer/Xcode/DocumentationCache", 1_200, .review)]),
        Engine.category("conda-cache", "conda package cache", "Sample", .review, .redownload, [item("conda-0", "miniconda3/pkgs", 2_600, .review)],
                        prunes: true),
        Engine.category("dev-tool-caches", "Other developer caches", "Sample", .review, .redownload, [
            item("dtc-0", ".bundle/cache", 300, .review, seen + [.owningApp(name: "Bundler")])]),
        // mxrsv/tinysift#35: a superseded release is Safe and ticked ahead; an installer's backup is Review, waits and goes to the Trash.
        Engine.category("agent-releases", "Old coding agent releases", "Sample", .review, .redownload, [
            item("ar-claude-0", ".local/share/claude/versions/2.1.329", 360, .safe),
            item("ar-claude-1", ".local/share/claude/versions/2.0.75.backup.1766426061077", 280, .review)]),
        Engine.category("nvm-versions", "Unused Node versions (nvm)", "Sample", .review, .redownload, [
            item("nvm-0", ".nvm/versions/node/v20.20.2", 160, .review)]),
        Engine.category("rustup-toolchains", "Unused Rust toolchains", "Sample", .review, .redownload, [
            item("rust-0", ".rustup/toolchains/1.99.0-aarch64-apple-darwin", 470, .review)], desktop: .removeWithTool),
        // The longest real shape: Claude Code names a project's folder after its whole path.
        Engine.category("agent-transcripts", "Old coding agent transcripts", "Sample", .review, .trashOnly, [
            item("at-0", ".codex/sessions/2026/10/30", 900, .review),
            item("at-1", ".claude/projects/-Users-me-Documents-Development-Personal-client-portal--claude-worktrees-checkout-redesign/0b4e1f2c-5d6e-4f70-8a9b-1c2d3e4f5a6b.jsonl",
                 120, .review, seen + [.agentProject(name: "checkout-redesign")]),
            item("at-2", ".claude/projects/-Users-me-Developer-app/7c1d2e3f-9a8b-4c7d-8e6f-5a4b3c2d1e0f.jsonl", 40, .review, seen + [.agentProject(name: "app")]),
            // A session core could not name keeps its file's name (130 of 231 were named on the owner's Mac, 2026-11-30).
            item("at-3", ".claude/projects/-Users-me-Developer-payments-reconciliation-service-monorepo/4d5e6f70-1a2b-4c3d-9e8f-7a6b5c4d3e2f.jsonl",
                 30, .review, seen + [.agentProject(name: "payments-reconciliation-service-monorepo")]),
            item("at-4", ".claude/projects/-Users-me-Developer-old/9f8e7d6c-5b4a-4321-8fed-cba987654321.jsonl", 10, .review)],
            refused: [FfiRefusedPath(path: "\(home)/.claude/projects/-Users-me-Developer-tinysift", reason: "Claude Code runs in this project")]),
        // CE-A2: a Solana program's `target/deploy` holds its keypair, so it is never offered; the rest of `target` is.
        Engine.category("rust-targets", "Rust target", "Sample", .review, .rebuild(command: "cargo build"), [
            item("rt-0", "Developer/anchor-app/target/debug", 2_400, .safe, [.manifestModified(file: "Cargo.toml", at: Engine.day(2026, 9, 2))]),
            item("rt-1", "Developer/anchor-app/target/sbf-solana-solana", 900, .safe, [.manifestModified(file: "Cargo.toml", at: Engine.day(2026, 9, 2))])],
            refused: [FfiRefusedPath(path: "\(home)/Developer/anchor-app/target/deploy",
                                     reason: "deploy/ holds a program keypair, which is the program's id; a rebuild makes a new one")]),
        Engine.category("device-updates", "iPhone and iPad updates", "Sample", .review, .redownload, [
            item("du-0", "Library/iTunes/iPhone Software Updates/iPhone17,1_26.1_23B85_Restore.ipsw", 9_800, .review)]),
        // Offline Site Data, so the results list has 21 rows (scripts/table-scenes.txt) after Docker left Smart Clean (#68).
        Engine.category("browser-offline-data", "Offline site data", "Sample", .review, .trashOnly, [
            item("bod-0", "Library/Application Support/Google/Chrome/Default/Service Worker/CacheStorage", 520, .review)]),
    ] + empty(["quarantine", "macos-installers"])
}
#endif
