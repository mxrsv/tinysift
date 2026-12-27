import Foundation

/// What the Clean card screens offer and how they say it (SC, CD2, CD7, CS1).
/// Pure data: no engine, no UI. Engine IDs are the canonical category IDs; a category that is not listed here is never
/// offered on a card screen, so SC1 holds by construction (`CleanCatalogTests` asserts it).
enum CleanCatalog {
    /// The three Clean screens that show cards. Applications and Storage Explorer stay lists.
    enum Screen: String, CaseIterable {
        case cachesLogs, developer, filesTrash

        var title: String {
            switch self {
            case .cachesLogs: "Caches & Logs"
            case .developer: "Developer"
            case .filesTrash: "Files & Trash"
            }
        }

        /// Which of the five fixed hues (`Theme.cleanHueHex`, five of them) the screen wears: its place in the catalogue. A screen past the fifth has
        /// none and is drawn grey, so a hue never moves from one screen to another (RD9).
        var hueSlot: Int? {
            guard let index = Self.allCases.firstIndex(of: self), index < CleanRoundRing.hueSlots else { return nil }
            return index
        }
    }

    /// What the pill's pastel fill says: fine to remove, take a look first, cannot be undone, or just a label.
    enum PillTone { case ok, warn, danger, neutral }

    /// One card: a labelled group of categories (opens a group view) or a single category (opens its page).
    struct Card: Equatable {
        let id: String
        let title: String
        let pill: String
        let tone: PillTone
        let caption: String
        let categoryIDs: [String]
        /// A labelled group opens a group view first; a single category opens its page directly.
        let isGroup: Bool
    }

    private static func card(_ id: String, _ title: String, _ pill: String, _ tone: PillTone, _ caption: String, _ ids: [String] = []) -> Card {
        Card(id: id, title: title, pill: pill, tone: tone, caption: caption, categoryIDs: ids.isEmpty ? [id] : ids, isGroup: !ids.isEmpty)
    }

    /// The cards of each screen, in the order shown before a scan (after a scan they sort by size).
    static var cards: [Screen: [Card]] {
        if FoundMoreSwitch.isOn { return SandboxAndWebCachesSwitch.isOn ? everythingWithSandbox : everything }
        return SandboxAndWebCachesSwitch.isOn ? withSandboxAndWebCaches : releasedCards
    }

    private static let everything = withFoundMore(releasedCards)
    private static let everythingWithSandbox = withFoundMore(withSandboxAndWebCaches)

    /// `cards` with what `FoundMoreSwitch` adds: the simulator systems and pnpm's stores leave the groups a scan ticks, and npx's packages
    /// join. The cut-over moves these into `releasedCards`. Caches of unknown apps shares App Caches' categories, so `smartCards` adds it.
    private static func withFoundMore(_ cards: [Screen: [Card]]) -> [Screen: [Card]] {
        var cards = cards
        cards[.developer] = (cards[.developer] ?? []).flatMap { old -> [Card] in
            func without(_ id: String) -> Card {
                Card(id: old.id, title: old.title, pill: old.pill, tone: old.tone, caption: old.caption, categoryIDs: old.categoryIDs.filter { $0 != id },
                     isGroup: old.isGroup)
            }
            switch old.id {
            case "pkg":
                return [without(FoundMore.pnpmID),
                        card(FoundMore.pnpmID, "Unused pnpm packages", "Downloads again", .ok, "pnpm decides what goes · not in the total"),
                        card(FoundMore.npxID, "Packages npx downloaded", "Downloads again", .ok, "Tools that use them may be running")]
            case "xc":
                return [without("simulator-runtimes"),
                        card(FoundMore.simulatorsID, "Simulators", "Downloads again", .warn, FoundMore.simulatorsRestore, ["simulator-runtimes"])]
            default: return [old]
            }
        }
        return cards
    }

    /// The caches no app claims, over App Caches' categories.
    static func unknownCaches(beside apps: Card) -> Card {
        Card(id: FoundMore.unknownID, title: "Caches of unknown apps", pill: "Review first", tone: .warn,
             caption: "TinySift can’t tell which app they belong to", categoryIDs: apps.categoryIDs, isGroup: true)
    }

    /// `releasedCards` with what `SandboxAndWebCachesSwitch` adds. The cut-over moves these into that table.
    static let withSandboxAndWebCaches: [Screen: [Card]] = {
        var cards = releasedCards
        cards[.cachesLogs] = (cards[.cachesLogs] ?? []).flatMap { old -> [Card] in
            guard old.id == "user-caches" else { return [old] }
            return [card(old.id, old.title, old.pill, old.tone, old.caption, old.categoryIDs + ["sandbox-caches"]),
                    // No single app owns a shared folder, so none can be asked to quit: never ticked ahead.
                    card("group-caches", "Shared App Caches", "Review first", .warn, "Caches that several apps of one developer share")]
        }
        cards[.filesTrash] = (cards[.filesTrash] ?? []).flatMap { old -> [Card] in
            guard old.id == "browser-offline-data" else { return [old] }
            // As a site's offline copy: it can hold what the person saved to read offline.
            return [old, card("app-offline-data", "Offline App Data", "Your files", .warn, "Copies apps keep to work offline · moves to the Trash")]
        }
        return cards
    }()

    /// What a release offers; `scripts/export-site-metadata.mjs` reads this table.
    static let releasedCards: [Screen: [Card]] = [
        .cachesLogs: [
            // Wave A (CE-A6): Electron apps' caches in Application Support join App Caches.
            card("user-caches", "App Caches", "Rebuilds itself", .ok, "Apps recreate these when needed", ["user-caches", "electron-app-caches"]),
            // CE-A7 (owner, 2026-11-30): the Chromium browsers' GPU and shader caches join Browser Caches; the Browsers page this card opens
            // (B7) shows them in each profile's Space, so the page lists every byte the card's tick takes.
            card("browser-caches", "Browser Caches", "Rebuilds itself", .ok, "Safari, Arc, Firefox… recreate these", ["browser-caches", "browser-profiles"]),
            card("chat", "Chat & Streaming Caches", "Rebuilds itself", .ok, "Slack, Discord, Music… · offline downloads stay", ["chat-caches", "streaming-caches"]),
            card("logs", "Logs & Crash Reports", "Rebuilds itself", .ok, "Only useful for troubleshooting", ["user-logs", "crash-reports", "agent-logs"]),
            card("font-quicklook-caches", "Font & Quick Look Caches", "Rebuilds itself", .ok, "macOS recreates these"),
            card("adv", "Gatekeeper History", "Review first", .warn, "macOS asks again before opening approved downloads", ["quarantine"]),
        ],
        .developer: [
            card("pkg", "Downloaded packages", "Downloads again", .ok, "Cargo, npm, pnpm, Yarn, uv, Bun, pip, Go, Gradle & Maven, conda and more",
                 ["cargo", "npm", "pnpm", "yarn", "uv", "bun-cache", "pip-cache", "go-cache", "gradle-maven", "conda-cache", "dev-tool-caches"]),
            card("out", "Project build files", "Review first", .warn, "node_modules, Rust target, build folders, Python environments",
                 ["node-modules", "rust-targets", "build-folders", "python-caches"]),
            card("ed", "Editor data", "Rebuilds itself", .ok, "VS Code and JetBrains caches and logs", ["vscode", "jetbrains"]),
            card("xc", "Xcode & Simulators", "Review first", .warn, "Build files, archives, device support, documentation, simulators",
                 ["xcode-derived", "xcode-archives", "xcode-devicesupport", "xcode-caches", "ios-simulators", "simulator-devices", "system-simulator-caches",
                  "simulator-runtimes", "simulator-runtime-images"]),
            card("xcode-previews", "Xcode Previews", "Rebuilds itself", .ok, "SwiftUI preview builds and their simulators"),
            card("homebrew", "Homebrew Cleanup", "Downloads again", .ok, "Old versions and downloads older than 30 days"),
            card("models", "AI models", "Large downloads", .warn, "Hugging Face, LM Studio and Ollama models", ["huggingface", "lmstudio-models", "ollama-models"]),
            // The old releases coding agents leave behind, apart from the test browsers below: one group, one consequence each.
            card("agent-versions", "Old agent versions", "Downloads again", .ok, "Old Claude Code, Codex, Cursor and Copilot versions",
                 ["codex-runtimes", "codex-releases", "agent-releases"]),
            // Puppeteer's, Playwright's and Cypress's browsers come back only when you run their install command (or reinstall the
            // package with its install script allowed): ticked ahead since D2, and the confirmation names the command.
            card("test-browsers", "Test browsers", "Review first", .warn, "Playwright, Puppeteer and Cypress browsers",
                 ["puppeteer", "playwright", "cypress"]),
            // CE-A11, I3: Node versions and Rust toolchains no project names; only the toolchains are ticked ahead (D2).
            card("tools", "Old toolchains", "Review first", .warn, "Node versions and Rust toolchains no project names", ["nvm-versions", "rustup-toolchains"]),
            card("android-sdk", "Android SDK Caches", "Downloads again", .ok, "Emulator images and SDK caches"),
        ],
        .filesTrash: [
            card("downloads-old", "Old Downloads", "Your files", .warn, "Not opened for 30+ days · moves to the Trash"),
            card("screenshots-old", "Old Screenshots", "Your files", .warn, "Not modified for 30+ days · moves to the Trash"),
            card("mail-attachments", "Mail Attachments", "Your files", .warn, "Saved by Mail · moves to the Trash"),
            // B33: sites' offline copies can hold a page saved for offline reading, so this is
            // one of your files, never `Browser Caches` and never ticked ahead.
            card("browser-offline-data", "Offline Site Data", "Your files", .warn, "Copies sites keep to work offline · moves to the Trash"),
            // CE-A5, I1: a conversation is the only copy, so it is one of your files, never ticked ahead and always moved to the Trash.
            card("agent-transcripts", "Agent Transcripts", "Your files", .warn, "Claude Code and Codex sessions idle for 14+ days · moves to the Trash"),
            // CE-A8: large downloads Finder and the App Store fetch again; only Finder's updates are ticked ahead (D2).
            card("installers", "Updates & Installers", "Downloads again", .warn, "iPhone and iPad updates, macOS installers", ["device-updates", "macos-installers"]),
            card("trash", "Trash", "Can’t undo", .danger, "Emptying it deletes for good"),
        ],
    ]

    /// Plain-language names for rows and pages; the engine label stays beside them as the tool name. A category not listed
    /// here keeps its engine label.
    static let plainNames: [String: String] = [
        "cargo": "Rust packages", "npm": "JavaScript packages", "pnpm": "JavaScript packages", "yarn": "JavaScript packages",
        "uv": "Python packages", "bun-cache": "Bun packages", "pip-cache": "pip packages", "go-cache": "Go packages", "gradle-maven": "Java packages",
        "node-modules": "JavaScript project folders", "rust-targets": "Rust build files", "build-folders": "Build folders", "python-caches": "Python environments",
        "vscode": "VS Code data", "jetbrains": "JetBrains data",
        "xcode-derived": "Xcode build files", "xcode-archives": "Xcode app archives", "xcode-devicesupport": "Device debugging files",
        "ios-simulators": "Simulator caches", "simulator-devices": "Unavailable simulators", "system-simulator-caches": "System simulator caches",
        "simulator-runtimes": "Unused simulator systems", "simulator-runtime-images": "Simulator system images", "xcode-previews": "Xcode previews",
        "homebrew": "Homebrew old versions", "xcode-caches": "Xcode documentation and test devices",
        "conda-cache": "conda packages", "dev-tool-caches": "Ruby, PHP, Dart and .NET packages", "nvm-versions": "Old Node versions",
        "rustup-toolchains": "Old Rust toolchains", "agent-releases": "Coding agent old versions", "agent-transcripts": "Agent transcripts",
        "agent-logs": "Coding agent logs", "electron-app-caches": "Electron app caches", "browser-profiles": "Browser GPU caches",
        "device-updates": "iPhone and iPad updates", "macos-installers": "macOS installers",
        "huggingface": "Hugging Face models", "lmstudio-models": "LM Studio models", "ollama-models": "Ollama models", "codex-runtimes": "Codex install leftovers", "codex-releases": "Codex old versions", "puppeteer": "Puppeteer browsers",
        "chat-caches": "Chat apps", "streaming-caches": "Streaming apps",
        "sandbox-caches": "Sandboxed app caches", "group-caches": "Shared app caches", "app-offline-data": "Offline app data",
        "npx-packages": "npx packages",
    ]

    /// Categories that show a size and Reveal in Finder but can never be selected or cleaned (SC3). `app-orphans` is listed
    /// here for the rule, but belongs to Applications' Leftovers, not to a card.
    static let reportOnly: Set<String> = ["system-simulator-caches", "app-orphans", "ollama-models"]

    /// The engine refuses nothing for these when they are named, so only this list keeps them out (SC1).
    static let neverOffered: Set<String> = ["docker", "docker-volumes", "time-machine-local"]

    /// Ticked ahead of time after a scan: what rebuilds itself or downloads again (CS1, PH8; BP1/BP6).
    /// Test browsers, Codex's old releases and install leftovers, Rust toolchains no project names, device support of older OS versions
    /// and device updates start ticked too (D2, owner 2026-12-20): some of them only come back when you install them again, which the
    /// confirmation then says (`comeBackOnlyByHand`). The two device groups may not come back at all (Xcode copies device support only from
    /// a device on that OS version, and Apple stops offering old updates); the owner kept them ticked knowing that (2026-12-26). Unticked:
    /// Project Output here (`startsSelected` adds it), Xcode archives, AI models, Gatekeeper History, macOS installers, everything of yours in Files & Trash,
    /// Android's SDK (its system images are one item of tens of GB) and old Node versions, which take the npm packages installed in them along for good. Simulator runtimes no simulator used: only
    /// the Safe ones, those installed more than 90 days ago (`ticksSafeItemsOnly`).
    static let tickedAhead: Set<String> = [
        "user-caches", "electron-app-caches", "sandbox-caches", "browser-profiles", "browser-caches", "chat-caches", "streaming-caches", "user-logs",
        "crash-reports", "agent-logs", "font-quicklook-caches",
        "cargo", "npm", "pnpm", "yarn", "uv", "bun-cache", "pip-cache", "go-cache", "gradle-maven", "conda-cache", "dev-tool-caches", "vscode",
        "jetbrains", "xcode-derived", "xcode-caches", "xcode-previews", "homebrew", "ios-simulators", "simulator-devices", "agent-releases",
        "simulator-runtimes",
        "puppeteer", "playwright", "cypress", "codex-releases", "codex-runtimes", "rustup-toolchains", "xcode-devicesupport", "device-updates",
    ]

    /// Categories core moves to the Trash in every delete mode although they sit in Rebuilt automatically, besides the models
    /// (`CleanModelNames`): a macOS installer takes hours to download again (tinysift-core `trash_in_every_mode`, mxrsv/tinysift#35), and a
    /// package npx downloaded may keep its own data beside its code.
    static let trashInEveryMode: Set<String> = ["macos-installers", FoundMore.npxID]

    /// Ticked ahead, but only their Safe items: a Review item waits for the user's tick, unlike OC23's rule for the rest of Rebuilt
    /// automatically (owner, 2026-11-30: keep Claude Code's `*.backup.*` releases unticked; core marks them Review). Until core marks
    /// the regular superseded releases Safe, every `agent-releases` item is Review, so the category starts unticked. Core marks an
    /// unused simulator runtime Safe only when it was installed more than 90 days ago and every device set was read (BP6); a newer one
    /// is listed as Review and waits for the user's tick.
    static let ticksSafeItemsOnly: Set<String> = ["agent-releases", "simulator-runtimes"]

    /// What core says downloads again (`ComesBack::Redownload`, `Rebuild`) but only when you install it yourself, with the name and the
    /// command or place the confirmation gives (`CleanCopy.installedAgain`). Puppeteer downloads its browser only from its install script,
    /// which current package managers block by default.
    static let installedByHand: [(id: String, name: String, how: String)] = [
        ("playwright", "Playwright browsers", "npx playwright install"),
        ("puppeteer", "Puppeteer browsers", "npx puppeteer browsers install"),
        ("cypress", "Cypress", "npx cypress install"),
        ("rustup-toolchains", "Rust toolchains", "rustup toolchain install <version>"),
        ("nvm-versions", "Node versions", "nvm install <version>"),
        ("simulator-runtimes", "simulator runtimes", "Xcode Settings"),
        ("macos-installers", "macOS installers", "App Store"),
    ]

    /// What comes back only when you install it again, each named in the confirmation; Old Toolchains' Review says how (build-review
    /// 2026-11-29).
    static let comeBackOnlyByHand = Set(installedByHand.map { $0.id })

    /// A confirmation that takes one of these never opens with "Apps and tools make these again": what you install again yourself, old
    /// releases nothing downloads a second time, and device files that return only with a device on that OS version or while Apple offers
    /// them. Data a tool kept in its npx package does not come back.
    static let notMadeAgain = comeBackOnlyByHand.union([FoundMore.npxID, "codex-releases", "codex-runtimes", "agent-releases",
                                                                "xcode-devicesupport", "device-updates"])

    /// Categories whose items sit inside another category's folders, by the outer one (user-caches lists every non-Apple folder of
    /// ~/Library/Caches, user-logs every entry of ~/Library/Logs). A scan of the outer category also scans these, unless they already have
    /// a result, so the consent rule "a path covering an unselected item is excluded" sees them: a row Clean of the outer
    /// category never removes a folder a category it has not met would have kept.
    static let overlapPartners: [String: [String]] = [
        "user-caches": ["browser-caches", "chat-caches", "streaming-caches", "jetbrains", "go-cache", "yarn"],
        "user-logs": ["crash-reports", "jetbrains"],
    ]

    /// Every category ID the card screens offer, in screen and card order.
    static var offeredIDs: [String] {
        Screen.allCases.flatMap { screen in (cards[screen] ?? []).flatMap(\.categoryIDs) }
    }

    static func screen(of categoryID: String) -> Screen? {
        Screen.allCases.first { screen in (cards[screen] ?? []).contains { $0.categoryIDs.contains(categoryID) } }
    }

    static func card(containing categoryID: String) -> Card? {
        Screen.allCases.lazy.compactMap { screen in self.cards[screen]?.first { $0.categoryIDs.contains(categoryID) } }.first
    }

    /// The name to show for a category: its plain name, else the engine label.
    static func displayName(of categoryID: String, engineLabel: String) -> String {
        plainNames[categoryID] ?? engineLabel
    }

    /// The tool name shown beside the plain one, only when it adds something.
    static func toolName(of categoryID: String, engineLabel: String) -> String? {
        guard let plain = plainNames[categoryID], plain != engineLabel else { return nil }
        return engineLabel
    }
}
