import Foundation
import TinyEngine

/// HC27, HC28 (FG4, AC-H16, AC-H17): every Smart Clean card's figure is exactly what a click on
/// it selects, read back from the same whole-selection pass that draws the round button, so a card never promises more than its click
/// takes. Two fixtures: traps where the consent guard and the overlap merge could tell the two apart, and the owner's Project Output of
/// 2_026-11-07 (sizes and risks from a read-only replay of the app's discovery; the paths are made up).
@MainActor enum SmartCleanFigureRuleTests {
    private typealias T = CleanTests

    static func run() async throws {
        for (name, universe) in [("traps", traps()), ("busy Mac", busyMac()), ("owner's Mac", ownerMac()), ("browser profiles", browserProfiles())] {
            try await everyCardTakesItsFigure(universe, fixture: name)
            try await allCardsAddUpToTheButton(universe, fixture: name)
        }
        try await theOwnersProjectsSplit()
        try await reviewTicksAndTheConfirmationKeepTheSum()
        try await browserProfilesStartAsTheirCardsSay()
        print("PASS: 11 SmartCleanFigureRule checks (each card's figure = what its click selects and every card selected adds up to the round button, on traps, the busy Mac, the owner's Mac and browser profiles; a scan ticks every profile's caches and never offline site data, App Caches is its own folders; Project Output 3.5 MB whole, Recent Projects the rest, unselected; a Review tick outside a click and the confirmation keep the button's figure)")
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

    /// After a scan: `Browser Caches` is every profile's caches, ticked; `Offline Site Data` is its own card and starts unticked; `App Caches`
    /// is its own folders, with no browser vendor folder in its figure.
    private static func browserProfilesStartAsTheirCardsSay() async throws {
        let (clean, cleanup) = await scanned(browserProfiles())
        defer { cleanup() }
        let cards = results(clean).cards
        let browsers = cards.first { $0.id == "browser-caches" }, offline = cards.first { $0.id == "browser-offline-data" }
        let apps = cards.first { $0.id == "user-caches" }
        try check(browsers?.availableBytes == 2_150 && browsers?.mark == .on, "Browser Caches is every profile's caches, ticked: \(String(describing: browsers))")
        try check(offline?.availableBytes == 780 && offline?.mark == .off && offline?.family == .filesTrash
                  && clean.selection.isDisjoint(with: ["off-chrome-default", "off-brave"]), "Offline Site Data is a card of its own, unticked: \(String(describing: offline))")
        try check(apps?.availableBytes == 650 && apps?.mark == .on, "App Caches is its own folders: \(String(describing: apps?.availableBytes))")
        try check(results(clean).button == .clean(CleanFigure(bytes: 2_800)), "the round button is the two ticked cards: \(results(clean).button)")
    }

    private static func scanned(_ categories: [FfiCleanCategory]) async -> (CleanState, () -> Void) {
        let (clean, engine, _, cleanup) = T.make()
        await engine.useCategories(categories)
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        return (clean, cleanup)
    }

    private static func results(_ clean: CleanState) -> SmartCleanResults {
        SmartCleanResults.make(clean: clean, basis: clean.headroomBasis, disk: SmartCleanDisk(capacity: 100_000_000_000, free: 10_000_000_000), xcode: .absent)
    }

    // MARK: Checks

    /// From nothing selected, one click per card: the card reads whole, its part of the whole-selection pass is its figure, and the round
    /// button's scope is exactly that card.
    private static func everyCardTakesItsFigure(_ universe: [FfiCleanCategory], fixture: String) async throws {
        let (clean, cleanup) = await scanned(universe)
        defer { cleanup() }
        let all = Set(clean.categories.map(\.id))
        let cards = results(clean).cards
        // With the Projects page on, the owner's Mac keeps two cards (its project output is the Projects page's).
        try check(cards.count >= 2, "\(fixture): the fixture draws cards: \(cards.map(\.id))")
        for card in cards {
            clean.setTicks(in: all, to: [])
            clean.toggle(card: card.id)
            let after = results(clean)
            let clicked = after.cards.first { $0.id == card.id }
            try check(clicked?.mark == .on && clicked?.selectedBytes == card.availableBytes,
                      "\(fixture): \(card.id) shows \(card.availableBytes) bytes, a click takes \(clicked?.selectedBytes ?? 0) (\(String(describing: clicked?.mark)))")
            try check(CleanCardsAdapter.amount(after.selection.totals).0 == card.availableBytes,
                      "\(fixture): with only \(card.id) selected the round button's scope is its figure")
        }
    }

    /// HC28: every card selected from nothing, the round button equals the figures the cards show, added up: the button comes from the
    /// unique-path pass, the figures from each card's own query.
    private static func allCardsAddUpToTheButton(_ universe: [FfiCleanCategory], fixture: String) async throws {
        let (clean, cleanup) = await scanned(universe)
        defer { cleanup() }
        clean.setTicks(in: Set(clean.categories.map(\.id)), to: [])
        for card in results(clean).cards { clean.toggle(card: card.id) }
        let layout = SmartCleanCards.make(clean: clean, basis: clean.headroomBasis)
        let figures = shownBytes(layout.cards)
        try check(layout.cards.allSatisfy { $0.mark == .on } && layout.sumBytes == figures && results(clean).button == .clean(layout.sum),
                  "\(fixture): every card selected, the button (\(layout.sumBytes) bytes) is the cards shown added up (\(figures))")
    }

    /// The bytes the cards show, added up: a fully ticked card its figure, or its part when Review ticked more than a click takes; a
    /// partial card its part.
    private static func shownBytes(_ cards: [SmartCleanCard]) -> UInt64 {
        cards.reduce(UInt64(0)) { $0 + ($1.mark == .on ? max($1.availableBytes, $1.selectedBytes) : $1.mark == .mixed ? $1.selectedBytes : 0) }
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
        try check(SmartCleanCards.make(clean: clean, basis: clean.headroomBasis).cards.first { $0.id == "user-caches" }?.mark == .mixed,
                  "only the private item ticked: the card is partial, not off")
    }

    /// AC-H17: the owner's 34.86 GB card becomes Project Output (the 7 idle projects) and Recent Projects (the rest), both selected
    /// (owner, 2026-12-02), and one click on Recent Projects takes exactly its figure off.
    private static func theOwnersProjectsSplit() async throws {
        // The build-output cards a folder's Smart Clean still shows (switch off reaches them).
        ProjectsPageSwitch.override = false
        defer { ProjectsPageSwitch.override = nil }
        let (clean, cleanup) = await scanned(ownerMac())
        defer { cleanup() }
        let before = results(clean)
        let idle = ownerProjects.filter { $0.1 == .safe }.reduce(UInt64(0)) { $0 + $1.2 }
        let inUse = ownerProjects.filter { $0.1 != .safe }.reduce(UInt64(0)) { $0 + $1.2 }
        let output = before.cards.first { $0.id == "out" }, recent = before.cards.first { $0.id == "recent" }
        try check(idle == 3_469_312 && output?.availableBytes == idle && output?.mark == .on,
                  "Project Output is the idle projects, whole: \(String(describing: output?.availableBytes)) \(String(describing: output?.mark))")
        try check(recent?.availableBytes == inUse && recent?.mark == .on, "Recent Projects holds the rest, selected: \(String(describing: recent?.availableBytes))")
        clean.toggle(card: "recent")
        let after = results(clean)
        try check(after.selection.totals.bytes == before.selection.totals.bytes - inUse && after.cards.first { $0.id == "recent" }?.mark == .off,
                  "one click on Recent Projects takes exactly its figure off")
        try check(after.button == .clean(CleanFigure(bytes: before.selection.totals.bytes - inUse)), "HC32: and the round button says so: \(after.button)")
        // SL8: the confirmation names the largest projects it takes and that they rebuild.
        let note = SmartCleanCards.rebuildNote(for: before.selection, basis: clean.headroomBasis, categories: clean.categories)
        try check(note == "p26, p15, p13 and 34 more rebuild on their next install or build.", "the confirmation's projects: \(note ?? "none")")
        try check(SmartCleanCards.rebuildNote(for: after.selection, basis: clean.headroomBasis, categories: clean.categories) == nil,
                  "nothing of Recent Projects selected: no sentence")
        var scope = CleanControlScope(name: "Smart Clean", removal: before.selection)
        scope.note = note
        let base = ConfirmationCopy(title: "Clean?", message: "This can't be undone.", confirmLabel: "Clean", isDestructive: true,
                                    cancelLabel: "Cancel", detail: nil)
        try check(CleanCardsConfirmation.copy(base, scope: scope).message.hasSuffix("This can't be undone. \(note ?? "")"),
                  "the sentence ends the confirmation's message")
    }
}
