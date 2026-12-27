import Foundation

// What the Smart Clean sheet says around its list (spec 2026-12-13-widget-board, D254 to D256): the figure and its bar over it, the one
// row for what the scan could not read in full, and the groups with nothing to clean. Rules only, from plain values: `BoardReviewModel`
// reads them from a live `CleanState`, `BoardReviewSummaryView` draws them.
//
// Public API
//   BoardReviewSummary         the found figure, the ticked amount, the bar's parts and the confirmation's split
//   BoardReviewGap             the groups not read in full, one sentence for them all, and a line with its reason for each
//   BoardReviewEmptySection    the groups with nothing to clean, under one heading per reason

/// D254: what the scan found, large and green, and how much of it is ticked.
struct BoardReviewSummary: Equatable {
    /// One listed group: what a tick on it takes, and what is ticked of it now.
    struct Group: Equatable {
        let id: String
        let found: UInt64
        let ticked: UInt64
    }

    /// The group's part of the bar: its share of the found total, and how much of that part is green.
    struct Part: Equatable, Identifiable {
        let id: String
        let share: Double
        let ticked: Double
    }

    /// One amount of the confirmation's split: its words in gray, its figure in ink.
    struct Split: Equatable {
        let words: String
        let figure: String

        /// `value` as `CleanCopy.splitParts` writes it: the words of a ceiling (`up to`) join the label, so only the number stands out.
        init(label: String, value: String, leads: [String]) {
            let lead = leads.first { !$0.isEmpty && value.hasPrefix($0 + " ") }
            words = lead.map { "\(label) \($0)" } ?? label
            figure = lead.map { String(value.dropFirst($0.count + 1)) } ?? value
        }
    }

    static let foundWord = "found"
    static let nothingSelected = "Nothing selected"

    /// `up to` or `about` before the number; empty for an exact figure or a floor.
    let lead: String
    /// `9.3 GB+`.
    let figure: String
    /// `9.3 GB+ selected`, `Nothing selected`; nil on a kept scan, where nothing can be ticked.
    let selected: String?
    /// Something is ticked: the words are in ink, not gray.
    let hasTicks: Bool
    let parts: [Part]
    let split: [Split]
    /// The whole block for VoiceOver.
    let spoken: String
    /// `2.8 GB more if you quit Google Chrome`, beside the split; nil when no open app holds a cache back.
    var more: String?

    /// `selectedFigure` is nil while nothing is ticked; `live` is false on a kept scan.
    init(lead: String, figure: String, spokenFigure: String, live: Bool, selectedFigure: String?, groups: [Group], split: [Split]) {
        self.lead = lead
        self.figure = figure
        hasTicks = live && selectedFigure != nil
        selected = live ? selectedFigure.map { "\($0) selected" } ?? Self.nothingSelected : nil
        let listed = groups.filter { $0.found > 0 }
        let total = listed.reduce(0.0) { $0 + Double($1.found) }
        parts = listed.map { group in
            Part(id: group.id, share: Double(group.found) / total,
                 ticked: live ? min(1, Double(group.ticked) / Double(group.found)) : 0)
        }
        self.split = hasTicks ? split : []
        let amounts = self.split.map { [$0.words, $0.figure].filter { !$0.isEmpty }.joined(separator: " ") }
        spoken = ([["\(spokenFigure) \(Self.foundWord)"], selected.map { [$0] } ?? [], amounts].flatMap { $0 }).joined(separator: ", ")
    }

    /// `up to 9.3 GB`: the found figure in one piece.
    var found: String { lead.isEmpty ? figure : "\(lead) \(figure)" }

    /// The footer: `2 of 3 groups selected`, `2 of 3 groups selected, 1 in part`. `cleans`: Clean can act; with no listed group ticked it
    /// takes only items with no size (an empty folder), and the footer never says that nothing is selected.
    static func count(_ ticked: Int, of groups: Int, partly: Int = 0, cleans: Bool = false) -> String {
        if ticked == 0, cleans { return noSize }
        let part = partly > 0 ? ", \(partly) in part" : ""
        return "\(ticked) of \(groups) \(groups == 1 ? "group" : "groups") selected\(part)"
    }

    static let noSize = "The selected items have no size"
}

/// D255: the groups the last scan could not read in full, in one row.
struct BoardReviewGap: Equatable {
    enum Cause: Equatable {
        /// Nothing of it could be read.
        case unread
        /// It is listed or was read, and some folders in it were not.
        case partly
        /// macOS keeps Safari's folders private: what else the group holds was read (`SmartCleanCards.needsAccess`).
        case needsAccess
        /// It offers nothing, and these apps' data could not be read or checked (`SandboxAndWebCaches.leftOut`).
        case leftOut([String])
        /// Its app is open, so the scan skipped it: the app as the sheet names it, and core's process name for Quit.
        case held(app: String, process: String)
        case failed

        fileprivate var rank: Int {
            switch self {
            case .unread: 0
            case .partly: 1
            case .needsAccess: 2
            case .leftOut: 3
            case .held: 4
            case .failed: 5
            }
        }

        var reason: String {
            switch self {
            case .unread: "Could not be read"
            case .partly: "Part of it could not be read"
            case .needsAccess: SmartCleanEmptyCard.Reason.needsAccessText
            case .leftOut(let apps): SandboxAndWebCaches.couldNotCheck(apps)
            case .held(let app, _): "Quit \(app), then scan again"
            case .failed: "Scan failed"
            }
        }
    }

    struct Group: Equatable, Identifiable {
        let id: String
        let name: String
        let cause: Cause
        /// Held by an app or failed, and some folders in it could not be read either.
        var alsoUnread = false
    }

    /// By cause, each in the order given.
    let groups: [Group]
    let sentence: String
    /// Full Disk Access can help: macOS kept TinySift out of a folder in some group, whatever else held it.
    let accessHelps: Bool
    /// Open apps are the only cause: the sentence names them all, so the row has their action and opens nothing.
    let heldOnly: Bool

    /// Nil when every group was read. `heldLine` names every held app and group (`SmartCleanCards.Layout.skippedLine`).
    init?(_ found: [Group], heldLine: String?) {
        guard !found.isEmpty else { return nil }
        groups = found.enumerated().sorted { ($0.element.cause.rank, $0.offset) < ($1.element.cause.rank, $1.offset) }.map(\.element)
        accessHelps = found.contains { $0.cause == .unread || $0.cause == .partly || $0.cause == .needsAccess || $0.alsoUnread }
        let allHeld = found.allSatisfy { if case .held = $0.cause { true } else { false } }
        if allHeld, !accessHelps, let heldLine {
            heldOnly = true
            sentence = heldLine
        } else {
            heldOnly = false
            let what = found.count == 1 ? found[0].name : "\(found.count) groups"
            sentence = "TinySift couldn’t fully scan \(what), so there may be more to clean."
        }
    }

    /// What a scan that found nothing says under this row.
    static let nothingInTheRest = "Nothing to clean in what TinySift could scan"

    /// The held apps, each once: their names and core's process names, for the row's own Quit.
    var heldApps: [(app: String, process: String)] {
        var seen: Set<String> = []
        return groups.compactMap { group in
            guard case .held(let app, let process) = group.cause, seen.insert(process).inserted else { return nil }
            return (app, process)
        }
    }
}

/// D256: groups with nothing to clean, under one heading that says why.
struct BoardReviewEmptySection: Equatable, Identifiable {
    enum Reason: String, CaseIterable {
        case nothing = "Nothing to clean"
        case cleaned = "Cleaned"
        case administrator = "Needs an administrator"
    }

    struct Group: Equatable, Identifiable {
        let id: String
        let name: String
    }

    let reason: Reason
    let groups: [Group]
    var id: Reason { reason }
    var title: String { reason.rawValue }

    /// The section without the group `id`; nil when nothing else is in it.
    func without(_ id: String) -> BoardReviewEmptySection? {
        let left = groups.filter { $0.id != id }
        return left.isEmpty ? nil : BoardReviewEmptySection(reason: reason, groups: left)
    }

    /// One section per reason that has a group, each keeping the order given.
    static func make(_ groups: [(id: String, name: String, reason: Reason)]) -> [BoardReviewEmptySection] {
        Reason.allCases.compactMap { reason in
            let own = groups.filter { $0.reason == reason }.map { Group(id: $0.id, name: $0.name) }
            return own.isEmpty ? nil : BoardReviewEmptySection(reason: reason, groups: own)
        }
    }
}
