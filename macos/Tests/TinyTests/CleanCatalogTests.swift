import Foundation

/// The card screens' catalogue (spec SC1–SC3, CD1, CD7, CS1, AC6, AC7).
@MainActor enum CleanCatalogTests {
    private typealias C = CleanCatalog

    /// The 61 category IDs the engine returns for the app's scan options: the 38 of the T0 audit
    /// Phase 2's six (2026-11-06-smart-clean-honest.md PH1–PH5), the Browsers page's
    /// offline site data (2026-11-21-browser-page.md B33), the two local model stores beside Hugging Face
    /// (2026-11-21-ai-models-card.md), Clean coverage wave A's twelve (2026-11-29-clean-coverage-expansion.md, core 02275d5) and the
    /// two test-runner categories beside Puppeteer (Playwright, Cypress): everything a card may name must be one of them.
    private static let enginePlaces: Set<String> = [
        "user-logs", "xcode-derived", "user-caches", "xcode-archives", "xcode-devicesupport", "xcode-previews", "cargo", "npm", "pnpm",
        "yarn", "uv", "bun-cache", "pip-cache", "puppeteer", "huggingface", "lmstudio-models", "ollama-models", "codex-runtimes", "codex-releases", "node-modules",
        "python-caches", "rust-targets", "build-folders", "gradle-maven", "jetbrains", "vscode", "ios-simulators", "simulator-devices",
        "system-simulator-caches", "simulator-runtimes", "simulator-runtime-images", "android-sdk", "go-cache", "homebrew", "docker",
        "downloads-old", "screenshots-old", "mail-attachments", "streaming-caches", "chat-caches", "browser-caches", "quarantine",
        "crash-reports", "app-orphans", "font-quicklook-caches", "trash", "browser-offline-data",
        "electron-app-caches", "xcode-caches", "agent-releases", "agent-transcripts", "agent-logs", "dev-tool-caches", "conda-cache",
        "nvm-versions", "rustup-toolchains", "device-updates", "macos-installers", "browser-profiles", "playwright", "cypress",
        "sandbox-caches", "group-caches", "app-offline-data",
    ]

    static func run() async throws {
        try everyCategoryIsOfferedOnce()
        try neverOfferedStayOut()
        try reportOnlyCannotBeTicked()
        try tickedAheadFollowsTheRule()
        try cardsAreWellFormed()
        try plainNamesAndLookups()
        try overlapPartnersAreOfferedCategories()
        try browserCategoriesKeepTheirMeaning()
        try waveACategoriesFollowOC23()
        print("PASS: 9 CleanCatalog checks (each category once and a real engine ID, never-offered IDs, report-only never ticked, ticked-ahead rule, card shape, plain names, overlap partners, browser caches ticked ahead and offline site data a file of yours, wave A's cards and ticks)")
    }

    private static func everyCategoryIsOfferedOnce() throws {
        let ids = C.offeredIDs
        try check(Set(ids).count == ids.count, "no category appears on two cards")
        try check(Set(ids).isSubset(of: enginePlaces), "every offered ID is one the engine returns")
        // The 64 places are the 62 offered ones, app-orphans, which belongs to Applications, and Docker, which the Docker page owns (DK6).
        try check(enginePlaces.subtracting(ids) == ["app-orphans", "docker"], "only app-orphans and docker are left out: \(enginePlaces.subtracting(ids))")
        try check(C.Screen.allCases.allSatisfy { !(C.cards[$0] ?? []).isEmpty }, "every card screen has cards")
        try check(C.cards[.filesTrash]?.map(\.id) == ["downloads-old", "screenshots-old", "mail-attachments", "browser-offline-data", "app-offline-data",
                                                     "agent-transcripts", "installers", "trash"], "Files & Trash order")
        try check(C.cards[.developer]?.count == 11 && C.cards[.cachesLogs]?.count == 7, "eleven Developer cards and seven Caches & Logs cards")
        // AM1, AM10, AC-M5: the models have their own card; old agent versions and test browsers each have theirs (2026-12-16).
        try check(C.card(containing: "huggingface")?.categoryIDs == ["huggingface", "lmstudio-models", "ollama-models"]
                  && C.card(containing: "huggingface")?.id == "models" && C.cardNames["models"] == "AI Models", "the AI Models card")
        try check(C.card(containing: "codex-releases")?.categoryIDs == ["codex-runtimes", "codex-releases", "agent-releases"]
                  && C.card(containing: "codex-releases")?.id == "agent-versions" && C.cardNames["agent-versions"] == "Old Agent Versions",
                  "Old Agent Versions holds the coding agents' old releases and nothing else")
        try check(C.card(containing: "playwright")?.categoryIDs == ["puppeteer", "playwright", "cypress"]
                  && C.card(containing: "playwright")?.id == "test-browsers" && C.cardNames["test-browsers"] == "Test Browsers",
                  "Test Browsers holds the three test runners' browsers")
        try check(CleanModelNames.categories.isDisjoint(with: C.tickedAhead) && CleanModelNames.categories.isDisjoint(with: C.startsSelected),
                  "AM4: no model category starts ticked")
        // SL3/PH1/PH2: Homebrew and Xcode Previews are cards of their own in Developer.
        try check(C.card(containing: "homebrew")?.categoryIDs == ["homebrew"] && C.card(containing: "xcode-previews")?.categoryIDs == ["xcode-previews"]
                  && C.screen(of: "homebrew") == .developer && C.screen(of: "xcode-previews") == .developer, "Homebrew and Xcode Previews have their own cards")
        // PH3–PH5: Bun and pip in Package Caches, build folders in Project Output, unavailable devices in Xcode & Simulators.
        try check(C.card(containing: "bun-cache")?.id == "pkg" && C.card(containing: "pip-cache")?.id == "pkg"
                  && C.card(containing: "build-folders")?.id == "out" && C.card(containing: "simulator-devices")?.id == "xc", "Phase 2 categories join their groups")
    }

    private static func neverOfferedStayOut() throws {
        try check(C.neverOffered == ["docker", "docker-volumes", "time-machine-local"], "SC1 as PH5 amends it: simulator devices are offered")
        try check(C.neverOffered.isDisjoint(with: C.offeredIDs), "never offered on a card")
        try check(C.neverOffered.isDisjoint(with: C.tickedAhead), "never ticked")
    }

    private static func reportOnlyCannotBeTicked() throws {
        try check(C.reportOnly == ["system-simulator-caches", "app-orphans", "ollama-models"], "SC3 set, without Docker, which no card offers (DK6), with Ollama (AM6)")
        try check(C.reportOnly.isDisjoint(with: C.tickedAhead), "a report-only category is never ticked ahead of time")
    }

    private static func tickedAheadFollowsTheRule() throws {
        // `sandbox-caches` is offered only while its switch is on (`SandboxAndWebCachesTests`).
        try check(C.tickedAhead.subtracting(["sandbox-caches"]).isSubset(of: C.offeredIDs), "only offered categories are ticked ahead")
        let files = (C.cards[.filesTrash] ?? []).flatMap(\.categoryIDs)
        try check(C.tickedAhead.intersection(files) == ["device-updates"], "of Files & Trash only device updates are ticked ahead (D2), never a personal file")
        let unticked = ["node-modules", "rust-targets", "build-folders", "python-caches", "xcode-archives",
                        "simulator-runtime-images", "huggingface", "lmstudio-models", "android-sdk", "quarantine", "nvm-versions", "macos-installers"]
        try check(C.tickedAhead.isDisjoint(with: unticked), "large or slow-to-return categories start unticked")
        // D2 (owner, 2026-12-20): these eight start ticked for everyone; what comes back only by hand is named in the confirmation.
        try check(C.tickedAhead.isSuperset(of: DefaultTicksTests.added) && C.startsSelected.isSuperset(of: DefaultTicksTests.added), "D2's eight groups are ticked ahead")
        let byHand: Set<String> = ["puppeteer", "playwright", "cypress"]
        try check(C.comeBackOnlyByHand.isSuperset(of: byHand.union(["rustup-toolchains"])) && C.comeBackOnlyByHand.count == C.installedByHand.count,
                  "test browsers and toolchains return by hand, each named once")
        // BP6 supersedes CS1 for simulator runtimes: core lists only runtimes no
        // simulator used, and marks Safe those installed more than 90 days ago; only those start ticked.
        try check(C.tickedAhead.contains("simulator-runtimes") && C.ticksSafeItemsOnly.contains("simulator-runtimes"),
                  "unused simulator runtimes are ticked ahead, their Safe items only")
        try check(C.ticksSafeItemsOnly.isSubset(of: C.tickedAhead), "a Safe-only category is one of the ticked-ahead ones")
        try check(["chat-caches", "streaming-caches", "vscode", "jetbrains", "xcode-derived"].allSatisfy(C.tickedAhead.contains), "the rebuild-itself kinds are ticked")
        // PH8/HC13: Phase 2's kinds that come back on their own start selected; build folders only when idle.
        try check(["homebrew", "xcode-previews", "bun-cache", "pip-cache", "simulator-devices"].allSatisfy(C.tickedAhead.contains), "Phase 2's rebuilt kinds are ticked")
        try check(C.startsSelected.contains("build-folders"), "build folders start with idle projects")
    }

    private static func cardsAreWellFormed() throws {
        let all = C.Screen.allCases.flatMap { C.cards[$0] ?? [] }
        try check(Set(all.map(\.id)).count == all.count, "card IDs are unique")
        try check(all.allSatisfy { !$0.title.isEmpty && !$0.pill.isEmpty && !$0.caption.isEmpty && !$0.categoryIDs.isEmpty }, "every card has a title, pill, caption and categories")
        try check(all.filter { !$0.isGroup }.allSatisfy { $0.categoryIDs == [$0.id] }, "a single card is one category under its own ID")
        try check(all.filter(\.isGroup).allSatisfy { !$0.categoryIDs.contains($0.id) || $0.categoryIDs.count > 1 }, "a group has its own ID")
        // Captions state only what the app does: it lists every project's build output and scans with 30 idle days.
        try check(!all.contains { $0.caption.contains("idle projects only") || $0.caption.contains("120") }, "no caption contradicts the scan options")
    }

    private static func plainNamesAndLookups() throws {
        try check(C.displayName(of: "node-modules", engineLabel: "node_modules") == "JavaScript project folders", "plain name replaces the label")
        try check(C.toolName(of: "node-modules", engineLabel: "node_modules") == "node_modules", "the tool name stays beside it")
        try check(C.displayName(of: "trash", engineLabel: "Trash") == "Trash" && C.toolName(of: "trash", engineLabel: "Trash") == nil, "no plain name keeps the label")
        try check(C.toolName(of: "ios-simulators", engineLabel: "Simulator caches") == nil, "a plain name equal to the label adds no tool name")
        try check(C.screen(of: "cargo") == .developer && C.screen(of: "quarantine") == .cachesLogs && C.screen(of: "trash") == .filesTrash, "screen of a category")
        try check(C.screen(of: "app-orphans") == nil && C.screen(of: "docker-volumes") == nil, "no screen for Applications' or never-offered IDs")
        try check(C.card(containing: "streaming-caches")?.id == "chat", "card of a category")
    }

    /// SN1, CS2: the categories a scan of an outer folder also asks for are real, offered, and never the outer category itself.
    private static func overlapPartnersAreOfferedCategories() throws {
        let offered = Set(C.offeredIDs)
        for (outer, partners) in C.overlapPartners {
            try check(offered.contains(outer) && Set(partners).isSubset(of: offered) && !partners.contains(outer) && Set(partners).count == partners.count,
                      "\(outer): partners are other offered categories, each once: \(partners)")
            try check(Set(partners).isDisjoint(with: C.reportOnly), "\(outer): a report-only category is never a partner")
        }
        try check(C.overlapPartners["user-caches"].map { ["browser-caches", "chat-caches", "streaming-caches"].allSatisfy($0.contains) } == true,
                  "user-caches lists Spotify's folder, so streaming, chat and browser caches are its partners")
    }

    /// Clean coverage wave A (Status "App follow-up"; OC23, I1, I3): each of the twelve
    /// new categories sits on the card the spec names, what comes back on its own is ticked ahead, with Rust toolchains and
    /// device updates since D2, and transcripts, Node versions and installers never are, nor start selected.
    private static func waveACategoriesFollowOC23() throws {
        let homes: [String: String] = [
            "electron-app-caches": "user-caches", "browser-profiles": "browser-caches", "agent-logs": "logs", "xcode-caches": "xc",
            "conda-cache": "pkg", "dev-tool-caches": "pkg", "agent-releases": "agent-versions", "nvm-versions": "tools", "rustup-toolchains": "tools",
            "agent-transcripts": "agent-transcripts", "device-updates": "installers", "macos-installers": "installers",
        ]
        for (id, card) in homes { try check(C.card(containing: id)?.id == card, "\(id) is on the \(card) card: \(String(describing: C.card(containing: id)?.id))") }
        let ticked: Set<String> = ["electron-app-caches", "browser-profiles", "agent-logs", "xcode-caches", "conda-cache", "dev-tool-caches", "agent-releases",
                                   "rustup-toolchains", "device-updates"]
        let unticked: Set<String> = ["agent-transcripts", "nvm-versions", "macos-installers"]
        try check(ticked.isSubset(of: C.tickedAhead), "the kinds that come back on their own are ticked ahead: \(ticked.subtracting(C.tickedAhead))")
        try check(unticked.isDisjoint(with: C.tickedAhead) && unticked.isDisjoint(with: C.startsSelected),
                  "transcripts (I1), Node versions (I3) and installers are never ticked ahead or selected by a scan")
        try check(C.screen(of: "agent-transcripts") == .filesTrash && C.card(containing: "agent-transcripts")?.pill == "Your files",
                  "a transcript is one of your files")
        try check(Set(homes.keys).allSatisfy { C.plainNames[$0] != nil && CleanCardsAdapter.toolLabels[$0] != nil }, "each has a plain name and a tool label")
        try check(["tools", "agent-transcripts", "installers"].allSatisfy { C.cardNames[$0] != nil && SmartCleanGroupSymbol.symbols[$0] != nil },
                  "the new cards have a Smart Clean name and a symbol")
    }

    /// R3, B16, B33: `Browser Caches` is still the one rebuilt category ticked ahead, now over every browser and profile; offline site data
    /// is its own card among your files, never part of `Browser Caches` and never ticked ahead, so a scan never selects it.
    private static func browserCategoriesKeepTheirMeaning() throws {
        try check(C.card(containing: "browser-caches")?.categoryIDs == ["browser-caches", "browser-profiles"] && C.screen(of: "browser-caches") == .cachesLogs
                  && C.tickedAhead.contains("browser-caches"), "Browser Caches holds browser caches and, since wave A, their GPU caches, on Caches & Logs, ticked ahead")
        let offline = C.card(containing: "browser-offline-data")
        try check(offline?.categoryIDs == ["browser-offline-data"] && offline?.isGroup == false && C.screen(of: "browser-offline-data") == .filesTrash
                  && offline?.pill == "Your files" && offline?.tone == .warn, "offline site data is a card of its own in Files & Trash: \(String(describing: offline))")
        try check(!C.tickedAhead.contains("browser-offline-data") && !C.startsSelected.contains("browser-offline-data"),
                  "offline site data is never ticked ahead or selected by a scan")
        try check(C.cardNames["browser-offline-data"] == "Offline Site Data" && SmartCleanGroupSymbol.of("browser-offline-data") == "globe"
                  && CleanState.requestableIDs.contains("browser-offline-data"), "its name, its symbol, and a scan may name it")
    }
}
