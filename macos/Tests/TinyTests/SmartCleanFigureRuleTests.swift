import Foundation
import TinyEngine

/// HC27, HC28 (FG4, AC-H16, AC-H17): every Smart Clean card's figure is exactly what a click on
/// it selects, read back from the same whole-selection pass that draws the round button, so a card never promises more than its click
/// takes. Four fixtures: traps where the consent guard and the overlap merge could tell the two apart, the busy Mac of the scenes, browser
/// profiles, and the owner's Project Output of 2026-11-07 (sizes and risks from a read-only replay of the app's discovery; the paths are
/// made up).
@MainActor enum SmartCleanFigureRuleTests {
    private typealias T = CleanTests

    static func run() async throws {
        try await everyCardIsWhatItsClickTakes("traps", traps(), cards: ["android-sdk", "downloads-old", "user-caches", "out", "recent"])
        try await everyCardIsWhatItsClickTakes("busy Mac", busyMac(), cards: [
            "trash", "pkg", "xc", "models", "user-caches", "downloads-old", "out", "xcode-previews", "browser-caches", "homebrew", "android-sdk", "ed",
            "chat", "logs", "mail-attachments", "test-browsers", "font-quicklook-caches", "screenshots-old", "recent",
        ])
        try await everyCardIsWhatItsClickTakes("owner's Mac", ownerMac(), cards: ["downloads-old", "user-caches", "out", "recent"])
        try await everyCardIsWhatItsClickTakes("browser profiles", browserProfiles(), cards: ["browser-caches", "downloads-old", "browser-offline-data", "user-caches"])
        try await theTrapsLeaveOutWhatAnotherCardHolds()
        try await aScanTicksEveryProfilesCachesAndNoOfflineData()
        try await projectOutputIsIdleAndRecentProjectsTheRest()
        try await anUnclaimedCacheWaitsForItsOwnTick()
        try await reviewTicksAndTheConfirmationKeepTheSum()
        print(
            "PASS: 6 SmartCleanFigureRule checks (each card's figure = what its click selects and every card selected adds up to the round button, on traps, the busy Mac, the owner's Mac and browser profiles; a click leaves out what another card holds; a scan ticks every profile's caches and never offline site data, App Caches is its own folders; Project Output 3.5 MB whole, Recent Projects the rest, unselected; a cache no app claims waits for its own tick; a Review tick outside a click and the confirmation keep the button's figure)"
        )
    }

    // MARK: Fixtures

    /// App Caches and Chat hold the same folder, both Review, so the consent guard decides it per click; an idle `.next` holds an active
    /// project's `node_modules`, so Project Output and Recent Projects meet at one path; Android SDK, given `prunes`, is a prune ("up to").
    private static func traps() -> [FfiCleanCategory] {
        [
            T.category("user-caches", risk: .review, candidates: [T.candidate("uc-1", size: 100, path: "/c/one"),
                                                                 T.candidate("uc-shared", risk: .review, size: 400, path: "/c/shared"),
                                                                 T.candidate("uc-secret", size: 50, path: "/c/secret", evidence: [.sensitive(reason: "key")])]),
            T.category("chat-caches", risk: .review, candidates: [T.candidate("chat-shared", risk: .review, size: 400, path: "/c/shared")]),
            T.category("build-folders", candidates: [T.candidate("next-idle", size: 900, path: "/p/kit/.next"),
                                                     T.candidate("dist-idle", size: 30, path: "/p/old/dist")]),
            T.category("node-modules", risk: .review, candidates: [T.candidate("nm-in-next", risk: .review, size: 600, path: "/p/kit/.next/node_modules"),
                                                                  T.candidate("nm-active", risk: .review, size: 700, path: "/p/app/node_modules")]),
            T.category("android-sdk", risk: .review, desktop: .removeWithTool, candidates: [T.candidate("sdk-1", risk: .review, size: 5_000, path: "/u/Library/Android/sdk/system-images")],
                       comesBack: .redownload, prunes: true),
            T.category("downloads-old", risk: .review, candidates: [T.candidate("dl-1", risk: .review, size: 2_000, path: "/u/dl")], comesBack: .trashOnly),
        ]
    }

    /// The busy Mac of the `smart-clean-busy` scene (`SmartCleanFixture.busy`, compiled only into snapshot builds), sizes in MB: every
    /// card has something, three start partial, and LM Studio's models, given `prunes`, stand in for a prune the scene no longer has.
    private static func busyMac() -> [FfiCleanCategory] {
        let mb: UInt64 = 1_000_000
        func one(_ id: String, _ size: UInt64, risk: FfiRisk = .safe, comesBack: FfiComesBack? = .appRecreates,
                 desktop: FfiDesktopAction = .moveToTrash) -> FfiCleanCategory {
            T.category(id, risk: risk, desktop: desktop, candidates: [T.candidate("\(id)-0", risk: risk, size: size * mb, path: "/busy/\(id)")],
                       comesBack: comesBack)
        }
        let projects = [1_700, 1_400, 3_600, 2_600].enumerated().map { index, size in
            T.candidate("nm-\(index)", risk: index < 2 ? .safe : .review, size: UInt64(size) * mb, path: "/busy/project-\(index)/node_modules")
        }
        return [
            one("xcode-derived", 8_000, comesBack: .rebuild(command: "Xcode build")), one("ios-simulators", 3_100),
            one("xcode-archives", 4_100, risk: .review, comesBack: .trashOnly), one("xcode-devicesupport", 4_300, risk: .review, comesBack: .redownload),
            one("trash", 15_900, risk: .destructive, comesBack: .notRecoverable, desktop: .emptyTrash),
            one("cargo", 4_200, comesBack: .redownload), one("npm", 3_500, comesBack: .redownload), one("gradle-maven", 6_000, comesBack: .redownload),
            one("huggingface", 9_800, risk: .review, comesBack: .redownload), one("puppeteer", 600, comesBack: .redownload),
            T.category("node-modules", risk: .review, candidates: projects, comesBack: .rebuild(command: "npm install")),
            T.category("user-caches", candidates: [T.candidate("uc-0", size: 4_100 * mb, path: "/busy/Caches/spotify"),
                                                   T.candidate("uc-1", size: 2_700 * mb, path: "/busy/Caches/figma")]),
            T.category("lmstudio-models", risk: .review, desktop: .removeWithTool, candidates: [
                T.candidate("lm-0", risk: .review, size: 4_100 * mb, path: "/busy/lmstudio/models/qwen"),
                T.candidate("lm-1", risk: .review, size: 1_500 * mb, path: "/busy/lmstudio/models/llama")],
                       comesBack: .redownload, prunes: true),
            one("homebrew", 2_300, risk: .review, comesBack: .redownload, desktop: .removeWithTool), one("xcode-previews", 2_900),
            one("downloads-old", 3_200, risk: .review, comesBack: .trashOnly), one("browser-caches", 2_400),
            one("android-sdk", 2_100, comesBack: .redownload), one("vscode", 1_900), one("chat-caches", 1_600), one("user-logs", 940),
            one("mail-attachments", 620, risk: .review, comesBack: .trashOnly), one("font-quicklook-caches", 310),
            one("screenshots-old", 10, risk: .review, comesBack: .trashOnly),
        ]
    }

    /// The owner's 45 Project Output items (7 idle, 3,469,312 bytes), App Caches and Old Downloads beside them.
    private static let ownerProjects: [(String, FfiRisk, UInt64, String)] = [
        ("node-modules", .review, 40_931_328, "/owner/p1/node_modules"),
        ("node-modules", .review, 13_959_168, "/owner/p2/node_modules"),
        ("node-modules", .review, 0, "/owner/p3/node_modules"),
        ("node-modules", .review, 0, "/owner/p4/node_modules"),
        ("node-modules", .review, 399_634_432, "/owner/p5/node_modules"),
        ("node-modules", .review, 533_794_816, "/owner/p6/node_modules"),
        ("node-modules", .review, 1_685_934_080, "/owner/p7/node_modules"),
        ("node-modules", .review, 1_312_575_488, "/owner/p8/node_modules"),
        ("node-modules", .review, 1_306_681_344, "/owner/p9/node_modules"),
        ("node-modules", .review, 1_395_273_728, "/owner/p10/node_modules"),
        ("node-modules", .safe, 4_096, "/owner/p11/node_modules"),
        ("node-modules", .review, 1_394_184_192, "/owner/p12/node_modules"),
        ("node-modules", .review, 1_686_618_112, "/owner/p13/node_modules"),
        ("node-modules", .review, 1_306_673_152, "/owner/p14/node_modules"),
        ("node-modules", .review, 1_686_622_208, "/owner/p15/node_modules"),
        ("node-modules", .review, 1_312_575_488, "/owner/p16/node_modules"),
        ("node-modules", .review, 1_305_640_960, "/owner/p17/node_modules"),
        ("node-modules", .review, 1_312_575_488, "/owner/p18/node_modules"),
        ("node-modules", .review, 1_312_575_488, "/owner/p19/node_modules"),
        ("node-modules", .review, 1_312_575_488, "/owner/p20/node_modules"),
        ("node-modules", .review, 1_312_612_352, "/owner/p21/node_modules"),
        ("node-modules", .review, 1_482_752, "/owner/p22/node_modules"),
        ("node-modules", .review, 23_334_912, "/owner/p23/node_modules"),
        ("node-modules", .review, 1_630_208, "/owner/kit/node_modules"),
        ("node-modules", .review, 0, "/owner/kit/.next/node_modules"),
        ("rust-targets", .review, 11_442_847_744, "/owner/p26/target"),
        ("rust-targets", .review, 37_191_680, "/owner/p27/target"),
        ("build-folders", .review, 319_488, "/owner/p28/dist"),
        ("build-folders", .review, 122_880, "/owner/p29/dist"),
        ("build-folders", .review, 158_576_640, "/owner/p30/.next"),
        ("build-folders", .review, 54_259_712, "/owner/p31/.next"),
        ("build-folders", .review, 36_864, "/owner/p32/dist"),
        ("build-folders", .review, 319_488, "/owner/p33/dist"),
        ("build-folders", .safe, 28_672, "/owner/p34/dist"),
        ("build-folders", .review, 32_768, "/owner/p35/dist"),
        ("build-folders", .review, 158_793_728, "/owner/p36/.next"),
        ("build-folders", .safe, 1_105_920, "/owner/p37/dist"),
        ("build-folders", .safe, 1_167_360, "/owner/p38/dist"),
        ("build-folders", .safe, 847_872, "/owner/p39/dist"),
        ("build-folders", .review, 631_906_304, "/owner/p40/.next"),
        ("build-folders", .safe, 143_360, "/owner/p41/dist"),
        ("build-folders", .safe, 172_032, "/owner/p42/dist"),
        ("build-folders", .review, 90_112, "/owner/p43/dist"),
        ("build-folders", .review, 211_939_328, "/owner/p44/.next"),
        ("build-folders", .review, 198_971_392, "/owner/kit/.next"),
    ]

    private static func ownerMac() -> [FfiCleanCategory] {
        let projects = Dictionary(grouping: ownerProjects.enumerated(), by: \.element.0).map { id, rows in
            T.category(id, risk: .review, candidates: rows.map { index, row in T.candidate("own-\(index)", risk: row.1, size: row.2, path: row.3) })
        }
        return projects.sorted { $0.id < $1.id } + [
            T.category("user-caches", candidates: [T.candidate("own-caches", size: 230_700_000, path: "/owner/Library/Caches/app")]),
            T.category("downloads-old", risk: .review, candidates: [T.candidate("own-dl", risk: .review, size: 427_000_000, path: "/owner/Downloads/old")],
                       comesBack: .trashOnly),
        ]
    }

    /// R3, B16, B33: core's widened `browser-caches` lists each profile's cache folders (two Chrome
    /// profiles, Brave, Safari), `browser-offline-data` each profile's `Service Worker/CacheStorage` beside them, and `user-caches` no
    /// longer offers an installed browser's vendor folder, so no path of one sits inside another's.
    private static func browserProfiles() -> [FfiCleanCategory] {
        let caches = "/u/Library/Caches", data = "/u/Library/Application Support"
        func cache(_ id: String, _ size: UInt64, _ path: String) -> FfiCleanCandidate { T.candidate(id, risk: .review, size: size, path: path) }
        return [
            T.category("browser-caches", risk: .review, candidates: [
                cache("bc-chrome-default", 900, "\(caches)/Google/Chrome/Default/Cache"),
                cache("bc-chrome-default-code", 300, "\(caches)/Google/Chrome/Default/Code Cache"),
                cache("bc-chrome-work", 500, "\(caches)/Google/Chrome/Profile 1/Cache"),
                cache("bc-chrome-gpu", 40, "\(data)/Google/Chrome/Default/GPUCache"),
                cache("bc-chrome-script", 60, "\(data)/Google/Chrome/Default/Service Worker/ScriptCache"),
                cache("bc-brave", 200, "\(caches)/BraveSoftware/Brave-Browser/Default/Cache"),
                cache("bc-safari", 150, "\(caches)/com.apple.Safari"),
            ]),
            T.category("browser-offline-data", risk: .review, candidates: [
                cache("off-chrome-default", 700, "\(data)/Google/Chrome/Default/Service Worker/CacheStorage"),
                cache("off-brave", 80, "\(data)/BraveSoftware/Brave-Browser/Default/Service Worker/CacheStorage"),
            ], comesBack: .trashOnly),
            T.category("user-caches", candidates: [T.candidate("uc-spotify", size: 400, path: "\(caches)/com.spotify.client"),
                                                   T.candidate("uc-figma", size: 250, path: "\(caches)/com.figma.Desktop")]),
            T.category("downloads-old", risk: .review, candidates: [T.candidate("dl-old", risk: .review, size: 1_000, path: "/u/Downloads/old.dmg")],
                       comesBack: .trashOnly),
        ]
    }

    private static func scanned(_ categories: [FfiCleanCategory]) async -> (CleanState, () -> Void) {
        let (clean, engine, _, cleanup) = T.make()
        await engine.useCategories(categories)
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        return (clean, cleanup)
    }

    // MARK: Checks

    /// The bytes the cards show, added up: a fully ticked card its figure, or its part when Review ticked more than a click takes; a
    /// partial card its part.
    private static func shownBytes(_ cards: [SmartCleanCard]) -> UInt64 {
        cards.reduce(UInt64(0)) { $0 + ($1.mark == .on ? max($1.availableBytes, $1.selectedBytes) : $1.mark == .mixed ? $1.selectedBytes : 0) }
    }

    private static func layout(_ clean: CleanState) -> SmartCleanCards.Layout { SmartCleanCards.make(clean: clean, basis: clean.headroomBasis) }

    /// Clicks every card alone, then all of them: the card's figure, the sizes of the items its click selected and the round button are one
    /// number. Beside other items, what a tool prunes is taken and not counted: the tool decides what goes. `cards` names the cards in order, so a fixture that stops making one fails instead of checking less. No fixture here has an
    /// item that asks for its own tick, which a figure counts and a click leaves.
    private static func everyCardIsWhatItsClickTakes(_ name: String, _ universe: [FfiCleanCategory], cards expected: [String]) async throws {
        let (clean, cleanup) = await scanned(universe)
        defer { cleanup() }
        let sizes = Dictionary(uniqueKeysWithValues: universe.flatMap(\.candidates).map { ($0.id, $0.sizeBytes) })
        let pruned = Set(universe.filter(\.prunes).flatMap(\.candidates).map(\.id))
        let start = layout(clean)
        try check(start.cards.map(\.id) == expected, "\(name): the cards: \(start.cards.map(\.id))")
        try check(start.sumBytes > 0 && start.sumBytes == shownBytes(start.cards), "\(name): after the scan the cards add up to the button: \(start.sumBytes)")

        let categories = Set(clean.categories.map(\.id))
        var all: Set<String> = []
        for card in start.cards {
            clean.setTicks(in: categories, to: [])
            clean.toggle(card: card.id)
            let after = layout(clean)
            let counted = clean.selection.isSubset(of: pruned) ? clean.selection : clean.selection.subtracting(pruned)
            let taken = counted.reduce(UInt64(0)) { $0 + (sizes[$1] ?? 0) }
            try check(taken == card.availableBytes && taken > 0, "\(name), \(card.id): the figure is \(card.availableBytes), its click takes \(taken)")
            try check(after.sum == card.available && after.sumBytes == taken, "\(name), \(card.id): the button reads \(after.sum.text), the card \(card.available.text)")
            try check(after.cards.filter(\.isSelected).map(\.id) == [card.id], "\(name), \(card.id): its click marks no other card")
            let clicked = after.cards.first { $0.id == card.id }
            try check(clicked?.mark == .on && clicked?.click == .done && clicked?.selectedBytes == taken && clicked?.figure == card.available.text,
                      "\(name), \(card.id): it reads the same once ticked: \(String(describing: clicked?.figure))")
            try check(all.isDisjoint(with: clean.selection), "\(name), \(card.id): no item is on two cards")
            all.formUnion(clean.selection)
            clean.toggle(card: card.id)
            try check(clean.selection.isEmpty, "\(name), \(card.id): a second click clears it: \(clean.selection.sorted())")
        }

        for card in start.cards { clean.toggle(card: card.id) }
        let every = layout(clean)
        try check(clean.selection == all && every.cards.allSatisfy { $0.mark == .on }, "\(name): every card ticked holds what each click took")
        try check(every.sumBytes == start.cards.reduce(0) { $0 + $1.availableBytes } && every.sumBytes == shownBytes(every.cards),
                  "\(name): every card selected adds up to the button: \(every.sumBytes)")
    }

    /// The three traps, by name: a folder App Caches and Chat both hold (Review) is in neither figure, a `.next` above an active
    /// project's `node_modules` is not in Project Output's, and a prune reads "up to".
    private static func theTrapsLeaveOutWhatAnotherCardHolds() async throws {
        let (clean, cleanup) = await scanned(traps())
        defer { cleanup() }
        let clicks = ["user-caches": ["uc-1"], "out": ["dist-idle"], "recent": ["nm-active", "nm-in-next"], "android-sdk": ["sdk-1"]]
        for (id, items) in clicks {
            clean.setTicks(in: Set(clean.categories.map(\.id)), to: [])
            clean.toggle(card: id)
            try check(clean.selection.sorted() == items, "a click on \(id) takes \(items): \(clean.selection.sorted())")
        }
        try check(layout(clean).cards.first { $0.id == "android-sdk" }?.available.mark == .upTo, "a prune's figure is a ceiling")
    }

    private static func aScanTicksEveryProfilesCachesAndNoOfflineData() async throws {
        let (clean, cleanup) = await scanned(browserProfiles())
        defer { cleanup() }
        let cards = Dictionary(uniqueKeysWithValues: layout(clean).cards.map { ($0.id, $0) })
        try check(clean.selection == [
            "bc-chrome-default", "bc-chrome-default-code", "bc-chrome-work", "bc-chrome-gpu", "bc-chrome-script", "bc-brave", "bc-safari",
            "uc-spotify", "uc-figma",
        ], "every profile's caches and the apps' own, no offline site data and no file of the user's: \(clean.selection.sorted())")
        try check(cards["browser-caches"]?.mark == .on && cards["browser-caches"]?.availableBytes == 2_150, "Browser Caches is every profile's")
        try check(cards["browser-offline-data"]?.mark == .off && cards["browser-offline-data"]?.availableBytes == 780, "offline site data is found, unticked")
        try check(cards["user-caches"]?.availableBytes == 650, "App Caches is its own folders, no browser's")
    }

    private static func projectOutputIsIdleAndRecentProjectsTheRest() async throws {
        let (clean, cleanup) = await scanned(ownerMac())
        defer { cleanup() }
        let cards = Dictionary(uniqueKeysWithValues: layout(clean).cards.map { ($0.id, $0) })
        let total = ownerProjects.reduce(UInt64(0)) { $0 + $1.2 }
        try check(cards["out"]?.mark == .on && cards["out"]?.availableBytes == 3_469_312, "Project Output is the seven idle items, whole and ticked")
        try check(cards["recent"]?.mark == .off && cards["recent"]?.availableBytes == total - 3_469_312, "Recent Projects is the rest, unticked")
    }

    /// A cache no app claims (a release script's work folder in ~/Library/Caches) may be the only copy of something: a scan never ticks it, and
    /// it has a group of its own, so neither App Caches' click nor Select all takes it.
    private static func anUnclaimedCacheWaitsForItsOwnTick() async throws {
        let claimed = T.candidate("uc-app", size: 300, path: "/c/app", evidence: [.owningApp(name: "Figma")])
        let release = T.candidate("uc-release", size: 5_000, path: "/c/tinysift-release", evidence: [.owningAppUnknown])
        func card(_ clean: CleanState, _ id: String = FoundMore.unknownID) -> SmartCleanCard? {
            SmartCleanCards.make(clean: clean, basis: clean.headroomBasis).cards.first { $0.id == id }
        }
        for risk in [FfiRisk.safe, .review] {
            let (clean, cleanup) = await scanned([T.category("user-caches", risk: risk, candidates: [claimed, release])])
            defer { cleanup() }
            try check(clean.selection == ["uc-app"] && card(clean, "user-caches")?.availableBytes == 300 && card(clean, "user-caches")?.mark == .on
                      && card(clean)?.availableBytes == 5_000 && card(clean)?.mark == .off,
                      "a scan ticks the claimed cache alone: \(clean.selection.sorted())")
            clean.toggle(card: "user-caches")
            clean.toggle(card: "user-caches")
            try check(clean.selection == ["uc-app"], "so does a click on App Caches: \(clean.selection.sorted())")
            clean.toggle(candidate: "uc-release")
            try check(clean.selection == ["uc-app", "uc-release"] && card(clean)?.selectedBytes == 5_000 && card(clean, "user-caches")?.selectedBytes == 300,
                      "a tick on its own row takes it, and its own card says so")
            clean.toggle(card: "user-caches")
            try check(clean.selection == ["uc-release"], "a click on App Caches clears App Caches alone")

            let (alone, end) = await scanned([T.category("user-caches", risk: risk, candidates: [release])])
            defer { end() }
            try check(alone.selection.isEmpty && card(alone)?.availableBytes == 5_000 && card(alone)?.mark == .off && card(alone, "user-caches") == nil,
                      "alone it is unticked, and its card is still listed")
            try check(alone.clickAdds(alone.categories[0]) == ["uc-release"], "its row's click is about it")
            alone.toggle(card: FoundMore.unknownID)
            try check(alone.selection == ["uc-release"], "and so is its card's")
            alone.toggle(card: FoundMore.unknownID)
            let results = SmartCleanRefreshResults.make(clean: alone)
            results.tickAll(in: alone)
            try check(alone.selection.isEmpty && !results.offersSelectAll, "Select all is not about it")

            // A folder its app made again and left empty has nothing to offer: it must not hide the other card.
            let empty = T.candidate("uc-empty", size: 0, path: "/c/empty", evidence: [.owningApp(name: "Figma")])
            let (hollow, stop) = await scanned([T.category("user-caches", risk: risk, candidates: [empty, release])])
            defer { stop() }
            try check(card(hollow)?.availableBytes == 5_000 && !hollow.selection.contains("uc-release"), "an empty claimed cache leaves the card reachable")

            // App Caches' other category holds something: neither its card nor Select all takes the unclaimed folder.
            let electron = T.candidate("ea-1", risk: .review, size: 200, path: "/a/Cursor/CachedData", evidence: [.owningApp(name: "Cursor")])
            let (two, close) = await scanned([T.category("user-caches", risk: risk, candidates: [release]),
                                              T.category("electron-app-caches", risk: .review, candidates: [electron])])
            defer { close() }
            try check(two.selection == ["ea-1"] && card(two, "user-caches")?.mark == .on && card(two, "user-caches")?.availableBytes == 200,
                      "the card is what Cursor holds")
            two.setTicks(in: ["user-caches", "electron-app-caches"], to: [])
            SmartCleanRefreshResults.make(clean: two).tickAll(in: two)
            try check(two.selection == ["ea-1"], "Select all leaves the unclaimed folder: \(two.selection.sorted())")
            two.setTicks(in: ["user-caches", "electron-app-caches"], to: ["uc-release"])
            try check(card(two)?.mark == .on && card(two)?.selectedBytes == 5_000 && card(two, "user-caches")?.selectedBytes == 0,
                      "ticked alone by hand it reads its own size, and nothing of App Caches")
            let sheet = BoardReview.make(clean: two, busy: false, now: Date(), xcode: .absent)
            try check(sheet.subtitle.contains(" selected of \(CleanCopy.bytes(5_200)) found"), "the sheet's line is of all that was found: \(sheet.subtitle)")
        }
    }

    /// A private-looking item ticked in Review is in the card's part, so the card shows it and the cards still add up to the button; the
    /// confirmation names the button's figure, a prune's "up to" included.
    private static func reviewTicksAndTheConfirmationKeepTheSum() async throws {
        let (clean, cleanup) = await scanned(traps())
        defer { cleanup() }
        clean.setTicks(in: Set(clean.categories.map(\.id)), to: [])
        clean.toggle(card: "user-caches")
        clean.toggle(card: "android-sdk")
        let layout = SmartCleanCards.make(clean: clean, basis: clean.headroomBasis)
        let scope = SmartCleanCards.confirmationScope(name: "Smart Clean", removal: layout.selection, clean: clean)
        let base = ConfirmationCopy(title: "Clean?", message: "This can't be undone.", confirmLabel: "Clean", isDestructive: true, cancelLabel: "Cancel", detail: nil)
        let amount = CleanFigure.amount(layout.sumBytes, mark: .upTo).replacingOccurrences(of: " ", with: "\u{00A0}")
        try check(layout.sum.mark == .upTo && scope.bytes == layout.sumBytes && CleanCardsConfirmation.copy(base, scope: scope).message.contains(amount),
                  "the confirmation names the button's figure: \(CleanCardsConfirmation.copy(base, scope: scope).message)")
        clean.setTicks(of: ["uc-secret"], to: ["uc-secret"])
        let ticked = SmartCleanCards.make(clean: clean, basis: clean.headroomBasis)
        let caches = ticked.cards.first { $0.id == "user-caches" }
        try check(caches?.mark == .on && caches?.figure == CleanFigure(bytes: 150).text && ticked.sumBytes == shownBytes(ticked.cards),
                  "a private item ticked in Review shows on its card and the cards add up: \(String(describing: caches?.figure)) \(ticked.sumBytes)")
        clean.setTicks(in: ["user-caches"], to: ["uc-secret"])
        try check(
            SmartCleanCards.make(clean: clean, basis: clean.headroomBasis).cards.first { $0.id == "user-caches" }?.mark == .mixed,
            "only the private item ticked: the card is partial, not off")
    }
}
