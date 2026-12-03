import Foundation

// The rows of a Headroom screen (CR2–CR6, CS5): plain values only, so the views
// and the checks need no engine. `CleanCardsAdapter` builds them from the real `CleanState`; the catalogue supplies the words.
//
// Public API
//   struct CleanRowModel      one ranked row: words, state, the amount its Clean removes, its bar parts, its one action
//   CleanRowModel.ordered     ranking by amount, still while a scan runs
//   struct CleanRoundModel    what the docked round button says and does (CR5)
//   struct CleanReportLine    the one sentence for a report-only category (CR3)

/// One part of a row's bar: the part the round button also removes (full tone) or only the row's own Clean removes (`own`).
struct CleanBarPart: Equatable, Sendable {
    enum Strength: Equatable, Sendable { case full, own }

    let bytes: UInt64
    let strength: Strength
}

/// A bar segment as a share of the screen's shared scale.
struct CleanBarSegment: Equatable, Sendable {
    let fraction: Double
    let strength: CleanBarPart.Strength
}

struct CleanRowModel: Identifiable, Equatable, Sendable {
    let id: String
    let screen: CleanCatalog.Screen
    var title: String
    var pill: String
    var caption: String
    var state: CleanUnitState = .notScanned
    /// What the row's Clean removes (CS2), each path once: the figure on the row equals what its Clean runs (CR6).
    var bytes: UInt64 = 0
    var mark: CleanSizeMark = .exact
    var items = 0
    var parts: [CleanBarPart] = []
    /// The row's Clean has something to run. False with results when every item needs a person's eye (Review only).
    var canClean = false
    /// Every item was cleaned: the row stays, dimmed, with this where its size was (CS5).
    var badge: CleanDoneBadge?
    /// An app was open, so one or more categories were left out.
    var skippedApp: String?
    var skippedCount = 0
    /// What the engine could not read.
    var permissionLine: String?
    /// Failed: core's own words for why the scan did not finish.
    var failureReason: String?
    /// Simulator runtime images were found but only System Settings can remove them, because Xcode is not installed (SC4).
    var opensSystemSettings = false

    init(card: CleanCatalog.Card, screen: CleanCatalog.Screen, state: CleanUnitState = .notScanned) {
        id = card.id
        self.screen = screen
        title = card.title
        pill = card.pill
        caption = card.caption
        self.state = state
    }

    // MARK: Words

    private var skippedLine: String { "Skipped while \(skippedApp ?? "an app") is open" }

    /// One caption (CR2): the catalogue's, until a state has something more useful to say.
    var captionText: String {
        switch state {
        case .nothingFound: "Nothing to clean"
        case .noPermission: permissionLine ?? "Needs permission to read this folder"
        case .failed: Self.failure(failureReason)
        case .skipped: skippedLine
        case .results: permissionLine ?? (skippedCount > 0 ? skippedLine : caption)
        case .reportOnly: opensSystemSettings ? CleanCopy.reportOnly(.xcodeNotInstalled) : caption
        case .notScanned, .scanning, .waiting: caption
        }
    }

    /// The figure in the amount column; nil where a word or a dash stands instead.
    var figure: CleanFigure? {
        switch state {
        case .results: CleanFigure(bytes: bytes, mark: mark)
        case .nothingFound: CleanFigure(bytes: 0)
        default: nil
        }
    }

    /// Core's own reason for a scan that failed or a tool that is missing, as one sentence. Never empty.
    static func failure(_ reason: String?) -> String {
        let text = (reason ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = text.first else { return "TinySift could not scan this." }
        let sentence = first.uppercased() + text.dropFirst()
        return sentence.hasSuffix(".") ? sentence : sentence + "."
    }

    var spoken: String {
        let amount: String? = switch state {
        case .scanning: "Scanning"
        case .waiting: "Waiting"
        case .notScanned: "Not scanned"
        case .results, .nothingFound: badge?.rawValue ?? figure?.spoken
        default: nil
        }
        return [title, pill, amount, captionText].compactMap { $0 }.joined(separator: ". ")
    }

    // MARK: Behaviour

    /// The row's own controls: Scan before a scan, Scan again after a skip or a failure, Allow access… when macOS refused, Review
    /// and Clean when there are results, Open System Settings… where the only thing found is for System Settings to remove (SC4).
    /// Nothing while it scans, waits, holds nothing or was cleaned.
    enum Action: Equatable, Sendable { case scan, scanAgain, allowAccess, reviewAndClean, openSystemSettings }

    var action: Action? {
        switch state {
        case .notScanned: .scan
        case .skipped, .failed: .scanAgain
        case .noPermission: .allowAccess
        case .results: badge == nil ? .reviewAndClean : nil
        case .reportOnly: opensSystemSettings ? .openSystemSettings : nil
        case .scanning, .waiting, .nothingFound: nil
        }
    }

    var isDim: Bool { badge != nil }

    // MARK: Bar (CR2)

    /// A row with something to show keeps at least a sliver.
    static let barMinimum = 0.03
    /// The groups whose bar splits by part (Xcode & Simulators): one segment per category instead of full and own.
    static let splitByPart: Set<String> = ["xc"]

    /// The scale the screen's bars share: the largest amount among rows a bar is drawn for.
    static func scale(of rows: [CleanRowModel]) -> UInt64 {
        rows.filter { $0.state == .results && $0.badge == nil }.map(\.bytes).max() ?? 0
    }

    /// The row's segments on `scale`: its total is `bytes / scale` of the track, shared out by `parts`.
    func bar(scale: UInt64) -> [CleanBarSegment] {
        guard state == .results, badge == nil, bytes > 0, scale > 0 else { return [] }
        let total = min(1, max(Self.barMinimum, Double(bytes) / Double(scale)))
        let weights = parts.filter { $0.bytes > 0 }
        let sum = Double(weights.reduce(UInt64(0)) { $0 &+ $1.bytes })
        guard sum > 0 else { return [CleanBarSegment(fraction: total, strength: .own)] }
        return weights.map { CleanBarSegment(fraction: total * Double($0.bytes) / sum, strength: $0.strength) }
    }

    // MARK: Order (CR2)

    /// Before a scan the catalogue's order; after one, the largest amount first. A row with nothing to size keeps its catalogue
    /// place after the sized ones. While a scan runs nothing moves: rows keep the order they had (`previous`, the ids as last
    /// shown), or the catalogue's when there was none.
    static func ordered(_ rows: [CleanRowModel], scanning: Bool, previous: [String] = []) -> [CleanRowModel] {
        let position = Dictionary(uniqueKeysWithValues: rows.enumerated().map { ($1.id, $0) })
        if scanning {
            let rank = Dictionary(uniqueKeysWithValues: previous.enumerated().map { ($1, $0) })
            guard !rank.isEmpty else { return rows }
            return rows.sorted { (rank[$0.id] ?? Int.max, position[$0.id] ?? 0) < (rank[$1.id] ?? Int.max, position[$1.id] ?? 0) }
        }
        func size(_ row: CleanRowModel) -> Int64 { row.state == .results ? Int64(clamping: row.bytes) : -1 }
        return rows.sorted { (size($1), position[$0.id] ?? 0) < (size($0), position[$1.id] ?? 0) }
    }
}

// MARK: The round button (CR5)

struct CleanRoundModel: Equatable, Sendable {
    enum Intent: Equatable, Sendable {
        case scan, stop, clean
        /// Opens the Review sheet on this row, the screen's largest.
        case review(rowID: String)
        /// A run is under way; the button waits.
        case cleaning
    }

    var intent: Intent
    var title: String
    var detail: String?
    var accessibility: String

    var isEnabled: Bool { intent != .cleaning }

    /// Scan when nothing is scanned on the screen, Stop while scanning, `Clean · size` for the screen's round-button scope
    /// (CS1, CS2), and Review on a screen with results but nothing in that scope (Files & Trash). Never a disabled button except
    /// while a run is under way.
    static func make(scanning: Bool, cleaning: Bool, rows: [CleanRowModel], roundBytes: UInt64, roundMark: CleanSizeMark, roundItems: Int) -> CleanRoundModel {
        if cleaning { return CleanRoundModel(intent: .cleaning, title: "Cleaning…", detail: nil, accessibility: "Cleaning") }
        if scanning { return CleanRoundModel(intent: .stop, title: "Stop", detail: nil, accessibility: "Stop scanning") }
        let scanned = rows.contains { $0.state != .notScanned }
        if roundItems > 0 {
            let amount = CleanFigure.amount(roundBytes, mark: roundMark)
            return CleanRoundModel(intent: .clean, title: "Clean", detail: amount, accessibility: "Clean \(CleanFigure(bytes: roundBytes, mark: roundMark).spoken)")
        }
        let largest = rows.filter { $0.state == .results && $0.badge == nil }.max { $0.bytes < $1.bytes }
        if scanned, let largest { return CleanRoundModel(intent: .review(rowID: largest.id), title: "Review", detail: nil, accessibility: "Review \(largest.title)") }
        return CleanRoundModel(intent: .scan, title: "Scan", detail: nil, accessibility: "Scan")
    }
}

// MARK: Report only (CR3)

/// A report-only category (Docker) is never ranked: one sentence at the end, with Reveal in Finder.
struct CleanReportLine: Equatable, Sendable {
    let name: String
    let caption: String
    let bytes: UInt64
    let mark: CleanSizeMark
    /// Where Reveal in Finder goes; nil when the engine named no folder.
    let revealPath: String?

    /// The words a card's title does not carry for the sentence ("Docker Cache" reads "Docker").
    static let names = ["docker": "Docker"]

    var text: String { sentence(CleanFigure.amount(bytes, mark: mark)) }
    /// `text` as VoiceOver says it: "Docker holds at least 1 MB in images and build cache. Report only."
    var spoken: String { sentence(CleanFigure(bytes: bytes, mark: mark).spoken) }

    private func sentence(_ amount: String) -> String { "\(name) holds \(amount) in \(caption.lowercased()). Report only." }
}
