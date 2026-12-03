import Foundation
import TinyEngine

extension CleanCategoryReading {
    var summary: CleanCategorySummary? {
        switch self {
        case .results(let summary), .reportOnly(let summary): summary
        default: nil
        }
    }

    var unitState: CleanUnitState {
        switch self {
        case .notScanned: .notScanned
        case .scanning: .scanning
        case .results: .results
        case .nothingFound, .unavailable: .nothingFound
        case .failed: .failed
        case .noPermission: .noPermission
        case .skipped: .skipped
        case .reportOnly: .reportOnly
        }
    }

    fileprivate var itemsLeft: Int { if case .results(let summary) = self { summary.itemCount } else { 0 } }
}

/// What one screen draws, worked out once per change of its inputs (`CleanRowsCache`): rows in catalogue order, the report-only
/// sentence, and the round button's scope.
struct CleanRowsContent: Equatable {
    var rows: [CleanRowModel] = []
    var report: CleanReportLine?
    /// The round button's scope on this screen (CS1, CS2): the figure on its button.
    var roundBytes: UInt64 = 0
    var roundMark: CleanSizeMark = .exact
    var roundItems = 0
    /// What the round button deletes for good: CR1's `+25.02 GB`. What it sends to the Trash stays out (SM3a).
    var roundDeletedBytes: UInt64 = 0
    /// The disk bar; nil while the startup disk is unknown.
    var reading: HeadroomReading?
}

/// Maps the real `CleanState` onto the rows of a Headroom screen (CR1–CR6, CS2, CS5).
/// Built once per render: it reads the run's outcomes a single time, which is the costly part after a clean. Pure data in, pure data
/// out, so the checks need no view. Every figure comes from `CleanHeadroomBasis`, the same query the control's Clean runs (CR6).
@MainActor struct CleanCardsAdapter {
    let clean: CleanState
    let screen: CleanCatalog.Screen
    /// Another action holds the shared guard, so a Clean waits.
    let busyElsewhere: Bool
    /// Without Xcode, simulator runtime images offer Open System Settings… instead of a cleanup (SC4).
    let xcode: XcodePresence
    let outcomes: [String: CleanItemOutcome]
    /// Items a run removed, or whose path went with another item's: out of every reading and total.
    let gone: Set<String>
    private let readings: [String: CleanCategoryReading]
    private let engineCategories: [String: FfiCleanCategory]
    private let queued: Set<String>

    init(clean: CleanState, screen: CleanCatalog.Screen, xcode: XcodePresence = .system, busyElsewhere: Bool = false) {
        self.clean = clean
        self.screen = screen
        self.xcode = xcode
        self.busyElsewhere = busyElsewhere
        let outcomes = clean.itemOutcomes()
        self.outcomes = outcomes
        let gone = Set(outcomes.filter { $0.value.isGone }.keys)
        self.gone = gone
        let categories = Dictionary(clean.categories.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        engineCategories = categories
        let ledger = clean.scopeLedger
        queued = ledger.queued
        var readings: [String: CleanCategoryReading] = [:]
        for id in (CleanCatalog.cards[screen] ?? []).flatMap(\.categoryIDs) {
            if ledger.scanning.contains(id) {
                readings[id] = .scanning
            } else if ledger.covered.contains(id) {
                readings[id] = categories[id].map { CleanState.reading(of: $0, gone: gone) } ?? .nothingFound
            } else {
                readings[id] = .notScanned
            }
        }
        self.readings = readings
    }

    var cards: [CleanCatalog.Card] { CleanCatalog.cards[screen] ?? [] }
    var screenIDs: Set<String> { Set(cards.flatMap(\.categoryIDs)) }
    var isScanning: Bool { clean.phase == .scanning }

    func reading(of id: String) -> CleanCategoryReading { readings[id] ?? .notScanned }

    /// A card made only of report-only categories (Docker): never ranked, never cleaned (CR3, SC3).
    static func isReportOnly(_ card: CleanCatalog.Card) -> Bool { card.categoryIDs.allSatisfy(CleanCatalog.reportOnly.contains) }

    // MARK: Screen

    /// `disk` is the startup disk's total and free bytes; without it the content carries no bar.
    func content(basis: CleanHeadroomBasis, disk: (capacity: Int64, free: Int64)?) -> CleanRowsContent {
        let round = basis.roundButton(screens: [screen])
        let roundIDs = round.candidateIDs
        var content = CleanRowsContent()
        content.rows = cards.filter { !Self.isReportOnly($0) }.map { row($0, basis: basis, roundIDs: roundIDs) }
        content.report = report()
        (content.roundBytes, content.roundMark) = Self.amount(round.totals)
        content.roundItems = round.totals.count
        content.roundDeletedBytes = round.deletedBytes
        content.reading = disk.map { basis.headroom(screens: [screen], capacity: $0.capacity, freeBytes: $0.free) }
        return content
    }

    // MARK: Rows

    private func row(_ card: CleanCatalog.Card, basis: CleanHeadroomBasis, roundIDs: Set<String>) -> CleanRowModel {
        let ids = card.categoryIDs
        let reads = ids.map { (id: $0, reading: reading(of: $0)) }
        var model = CleanRowModel(card: card, screen: screen)
        if reads.contains(where: { $0.reading == .scanning }) { model.state = .scanning; return model }
        if !queued.isDisjoint(with: ids) { model.state = .waiting; return model }
        let live = reads.filter { $0.reading.itemsLeft > 0 }
        let skipped = reads.compactMap { if case .skipped(let app) = $0.reading { app } else { nil } }
        let denied = reads.filter { $0.reading == .noPermission }
        let failures = reads.compactMap { if case .failed(let reason) = $0.reading { reason } else { nil } }
        let settings = reads.contains { needsSystemSettings($0.id) && $0.reading.summary != nil }

        if !live.isEmpty {
            let removal = basis.ownClean(in: Set(ids))
            model.state = .results
            (model.bytes, model.mark) = Self.amount(removal.totals)
            model.items = removal.totals.count
            model.canClean = !removal.isEmpty
            model.parts = parts(of: card, removal: removal, basis: basis, roundIDs: roundIDs)
            model.skippedApp = skipped.first
            model.skippedCount = skipped.count
            model.opensSystemSettings = settings
            if let first = denied.first { model.permissionLine = card.isGroup ? "Needs permission to read \(displayName(first.id))" : nil }
        } else if reads.allSatisfy({ [.nothingFound, .results, .reportOnly].contains($0.reading.unitState) }) {
            // Nothing found, or everything found was cleaned: the row stays, dimmed, with its badge (CS5). What was found may be
            // report only (SC3), which is not a cleanup either; the runtime images without Xcode send the person to System Settings (SC4).
            if let badge = doneBadge(of: ids) {
                model.state = .results
                model.badge = badge
            } else if settings {
                model.state = .reportOnly
                model.opensSystemSettings = true
            } else {
                model.state = .nothingFound
            }
        } else if !denied.isEmpty {
            model.state = .noPermission
        } else if !skipped.isEmpty {
            model.state = .skipped
            model.skippedApp = skipped.first
            model.skippedCount = skipped.count
        } else if let reason = failures.first {
            model.state = .failed
            model.failureReason = reason
        }
        return model
    }

    /// The bar's parts (CR2): the part the round button also removes in full tone, the rest in the dimmed tone; Xcode & Simulators
    /// splits by category instead.
    private func parts(of card: CleanCatalog.Card, removal: CleanRemoval, basis: CleanHeadroomBasis, roundIDs: Set<String>) -> [CleanBarPart] {
        if CleanRowModel.splitByPart.contains(card.id) {
            return card.categoryIDs.compactMap { id in
                let own = basis.ownClean(in: [id])
                guard own.totals.bytes > 0 else { return nil }
                return CleanBarPart(bytes: own.totals.bytes, strength: own.candidateIDs.isDisjoint(with: roundIDs) ? .own : .full)
            }
        }
        let total = removal.totals.bytes
        let inRound = removal.candidateIDs.intersection(roundIDs)
        guard !inRound.isEmpty else { return [CleanBarPart(bytes: total, strength: .own)] }
        let items = clean.categories.flatMap(\.candidates).filter { inRound.contains($0.id) }
        let full = min(total, CleanState.bytes(CleanState.withoutOverlaps(items)))
        return [CleanBarPart(bytes: full, strength: .full), CleanBarPart(bytes: total - full, strength: .own)].filter { $0.bytes > 0 }
    }

    /// The report-only sentence's facts: the first report-only card with a size (CR3).
    private func report() -> CleanReportLine? {
        for card in cards where Self.isReportOnly(card) {
            guard let id = card.categoryIDs.first, case .reportOnly(let summary) = reading(of: id) else { continue }
            let path = engineCategories[id]?.candidates.first?.path ?? Self.reportFolders[id]
            return CleanReportLine(name: CleanReportLine.names[id] ?? card.title, caption: card.caption, bytes: summary.bytes,
                                   mark: summary.isLowerBound ? .atLeast : .exact, revealPath: path)
        }
        return nil
    }

    /// SC4: only System Settings can remove the simulator runtime images when Xcode is not installed.
    func needsSystemSettings(_ id: String) -> Bool { id == "simulator-runtime-images" && !xcode.isInstalled() }

    /// Where Reveal in Finder goes when the engine sized a report-only category without naming a folder.
    private static let reportFolders = ["docker": NSHomeDirectory() + "/Library/Containers/com.docker.docker"]

    // MARK: Controls (CS2)

    /// What a row's Clean runs (CS2): every item of its categories except the ones the app never chooses. Its figure is the row's.
    func rowControl(_ id: String, basis: CleanHeadroomBasis? = nil) -> CleanControlScope? {
        guard let card = cards.first(where: { $0.id == id }), !Self.isReportOnly(card) else { return nil }
        return CleanControlScope(name: card.title, removal: (basis ?? clean.headroomBasis).ownClean(in: Set(card.categoryIDs)))
    }

    /// What the round button runs (CS1, CS2): the screen's categories that rebuild themselves.
    func roundControl(basis: CleanHeadroomBasis? = nil) -> CleanControlScope {
        CleanControlScope(name: screen.title, removal: (basis ?? clean.headroomBasis).roundButton(screens: [screen]))
    }

    /// Categories of a row that macOS refused to let the app read, for Allow access….
    func deniedCategories(of id: String) -> [String] {
        (cards.first { $0.id == id }?.categoryIDs ?? []).filter { reading(of: $0) == .noPermission }
    }

    /// Bytes and mark of a total: a pruned cache is counted apart (an upper bound), and the mark says how sure the figure is.
    nonisolated static func amount(_ totals: CleanScopeTotals) -> (UInt64, CleanSizeMark) {
        let mark = totals.mark
        return (mark == .upTo ? totals.pruneBytes : totals.bytes, mark)
    }

    // MARK: Words

    /// What the last run did, while it still leads the screen (CS5), and only where that run's categories are in view. A run with no
    /// scope (the old Clean screen) shows wherever it is asked.
    func resultLine(in visible: Set<String>) -> String? {
        guard clean.showsResult, let line = clean.runSummary.flatMap(CleanHeroCopy.resultLine) else { return nil }
        if let ran = clean.resultScope, ran.isDisjoint(with: visible) { return nil }
        return line
    }

    func displayName(_ id: String) -> String { CleanCatalog.displayName(of: id, engineLabel: engineLabel(id)) }

    /// The engine's label when it has scanned the category; before that the label the catalogue knows.
    func engineLabel(_ id: String) -> String {
        if let label = engineCategories[id]?.label { return label }
        if let tool = Self.toolLabels[id] { return tool }
        let card = cards.first { $0.categoryIDs.contains(id) }
        return card.map { $0.isGroup ? id : $0.title } ?? id
    }

    /// The neutral badge of a row every item of which a run dealt with: deleted beats moved, moved beats requested.
    func doneBadge(of ids: [String]) -> CleanDoneBadge? {
        Self.doneBadge(of: ids.flatMap { engineCategories[$0]?.candidates ?? [] }, outcomes: outcomes)
    }

    /// The same badge for `candidates`, given `CleanState.itemOutcomes()`; Smart Clean's cards ask it (CS5, SL8).
    nonisolated static func doneBadge(of candidates: [FfiCleanCandidate], outcomes: [String: CleanItemOutcome]) -> CleanDoneBadge? {
        let kinds = candidates.compactMap { outcomes[$0.id] }
        if kinds.contains(.deleted) { return .deleted }
        if kinds.contains(.moved) { return .inTheTrash }
        if kinds.contains(.requested) { return .requested }
        return kinds.contains(.alreadyRemoved) ? .alreadyRemoved : nil
    }

    /// The engine labels of the spec's plain-name table, for categories not scanned yet. Every offered category has one
    /// (`CleanCardsAdapterTests` holds it), so a name never falls back to its raw ID.
    static let toolLabels: [String: String] = [
        "cargo": "Cargo", "npm": "npm", "pnpm": "pnpm", "yarn": "Yarn", "uv": "uv", "bun-cache": "Bun", "pip-cache": "pip", "go-cache": "Go",
        "gradle-maven": "Gradle & Maven", "homebrew": "Homebrew", "xcode-previews": "Previews", "simulator-devices": "Simulator devices",
        "node-modules": "node_modules", "rust-targets": "Rust target", "build-folders": "Build folders", "python-caches": "Python caches & virtualenvs",
        "vscode": "VS Code", "jetbrains": "JetBrains", "xcode-derived": "DerivedData", "xcode-archives": "Archives",
        "xcode-devicesupport": "Xcode DeviceSupport", "ios-simulators": "Simulator caches", "system-simulator-caches": "System simulator caches",
        "simulator-runtimes": "Simulator runtimes", "simulator-runtime-images": "Simulator runtime images", "huggingface": "Hugging Face",
        "lmstudio-models": "LM Studio", "ollama-models": "Ollama",
        "codex-runtimes": "Codex install leftovers", "codex-releases": "Codex old releases", "puppeteer": "Puppeteer",
        "chat-caches": "Chat apps", "streaming-caches": "Streaming apps", "user-logs": "User logs", "crash-reports": "Crash reports",
        // The rest are core's own labels (tinysift-core `clean/providers`), for the categories the spec's table gives no tool name.
        "user-caches": "User caches", "browser-caches": "Browser caches", "font-quicklook-caches": "Font + QuickLook caches",
        "quarantine": "Gatekeeper quarantine events", "android-sdk": "Android SDK caches", "docker": "Docker images/build cache",
        "downloads-old": "Downloads (old files)", "screenshots-old": "Old screenshots", "mail-attachments": "Mail attachments",
        "browser-offline-data": "Offline site data", "trash": "User Trash",
        // Wave A: core's labels for its twelve new categories.
        "electron-app-caches": "App caches (Electron)", "browser-profiles": "Browser GPU and shader caches", "agent-logs": "Coding agent logs",
        "xcode-caches": "Xcode documentation and test devices", "conda-cache": "conda package cache", "dev-tool-caches": "Other developer caches",
        "agent-releases": "Old coding agent releases", "nvm-versions": "Unused Node versions (nvm)", "rustup-toolchains": "Unused Rust toolchains",
        "agent-transcripts": "Old coding agent transcripts", "device-updates": "iPhone and iPad updates", "macos-installers": "macOS installers",
    ]
}

extension CleanItemOutcome {
    /// The item is no longer on disk: a run removed it, or the path went with another item's.
    var isGone: Bool {
        switch self {
        case .deleted, .moved, .requested, .alreadyRemoved: true
        case .notCleaned: false
        }
    }
}
