import Foundation
import TinyEngine

/// One muted line under a Clean row: the owner, then what removing it does (CL1–CL3), the size glyphs (CL6) and the
/// strings of a row after a run (CL12–CL13). Built only from what the app already has; no SwiftUI, so tests cover it.
enum CleanRowLine {
    /// Rows where the approved mock rewords core's inclusion reason (keeps its meaning): the only hand-written lines.
    private static let overrides: [String: String] = [
        "system-simulator-caches": "Xcode Simulator · builds them again when a simulator boots",
        "quarantine": "macOS · “Are you sure you want to open it?” may come back",
        "user-logs": "Kept only for troubleshooting",
        "crash-reports": "Kept only for troubleshooting",
    ]

    /// Owners named in full before "and N more apps".
    private static let namedOwners = 2

    // MARK: Secondary line

    /// The row's line, or nil when the row says nothing more (no fact, or a warning note already carries it).
    /// `selection` lets a build output row say which projects a scan left unticked; `idleDays` is the number of the scan that produced it.
    static func secondary(for category: FfiCleanCategory, selection: Set<String> = [], pruned: Bool = false,
                          idleDays: Int = AppSettings.Default.buildOutputIdleDays) -> String? {
        if pruned { return prunedLine }
        if let override = overrides[category.id] { return override }
        if let line = leftUnticked(category, selection: selection, idleDays: idleDays) { return line }
        let owners = ownerNames(category)
        guard let consequence = consequence(category, owners: owners.count) else { return nil }
        guard let owner = ownerText(owners) else { return consequence }
        return "\(owner) · \(lowercasedFirst(consequence))"
    }

    /// A prunable cache's size is an upper bound the hero leaves out; the row says so where the size is.
    static let prunedLine = "Pruned by its own tool, so it frees less · not in the total above"

    /// "2 idle projects · 1 active in the last 14 days, left unticked": a build output row whose projects that are not idle are all
    /// unticked, which is what a scan does. Nil when every project is idle or the user ticked one of the others.
    static func leftUnticked(_ category: FfiCleanCategory, selection: Set<String>, idleDays: Int) -> String? {
        guard category.section == .buildOutput else { return nil }
        let idle = category.candidates.filter { $0.risk == .safe }
        let others = category.candidates.filter { $0.risk != .safe }
        guard !others.isEmpty, others.allSatisfy({ !selection.contains($0.id) }) else { return nil }
        let unknown = others.filter { $0.evidence.contains(.notGitRepo) }.count
        let active = others.count - unknown
        let parts = [idle.isEmpty ? nil : "\(idle.count) idle \(idle.count == 1 ? "project" : "projects")",
                     active == 0 ? nil : "\(active) active in the last \(idleDays) days",
                     unknown == 0 ? nil : "\(unknown) of unknown activity"]
        return parts.compactMap { $0 }.joined(separator: " · ") + ", left unticked"
    }

    /// What removing it does; nil for `notRecoverable`, whose own warning note is on the row.
    static func consequence(_ category: FfiCleanCategory, owners: Int = 0) -> String? {
        switch category.comesBack {
        case .rebuild, .redownload, .trashOnly: return category.comesBack.map(CleanCopy.comesBack)
        case .appRecreates: return owners > 1 ? "The apps recreate them" : CleanCopy.comesBack(.appRecreates)
        case .notRecoverable, nil: return nil
        }
    }

    /// Distinct `owningApp` names, largest item first; names the row's own label already says are left out.
    static func ownerNames(_ category: FfiCleanCategory) -> [String] {
        let label = category.label.lowercased()
        var seen = Set<String>(), names: [String] = []
        for candidate in category.candidates.sorted(by: { $0.sizeBytes > $1.sizeBytes }) {
            for case .owningApp(let name) in candidate.evidence where !name.isEmpty && !label.contains(name.lowercased()) {
                if seen.insert(name).inserted { names.append(name) }
            }
        }
        return names
    }

    /// "A", "A and B", "A, B and 1 more app", "A, B and 6 more apps".
    static func ownerText(_ names: [String]) -> String? {
        switch names.count {
        case 0: return nil
        case 1: return names[0]
        case 2: return "\(names[0]) and \(names[1])"
        default:
            let more = names.count - namedOwners
            return "\(names.prefix(namedOwners).joined(separator: ", ")) and \(more) more \(more == 1 ? "app" : "apps")"
        }
    }

    // MARK: Size

    /// The size and its mark: `+` after for at least (unreadable), `up to` before for an upper bound, `about` before for both
    /// (incomplete estimate).
    struct SizeText: Equatable {
        var mark: CleanSizeMark
        var value: String
        /// The words VoiceOver says for the mark ("at least 1 GB").
        var spoken: String
        /// The size as one string, `1,1 GB+`.
        var text: String { mark.write(value) }
    }

    static func size(_ category: FfiCleanCategory, bytes: UInt64? = nil) -> SizeText {
        let uncertainty = CleanCopy.uncertainty(category)
        let value = bytes ?? category.totalBytes
        return SizeText(mark: CleanSizeMark(uncertainty), value: CleanCopy.bytes(value), spoken: CleanCopy.spokenAmount(value, uncertainty: uncertainty))
    }

    // MARK: After a run

    /// A row whose every item is gone: an icon for the checkbox, a neutral badge for the size column, and its line.
    struct Cleaned: Equatable {
        var symbol: String
        var badge: String
        var line: String
        var spoken: String { "\(badge), \(line)" }
    }

    static func cleaned(_ category: FfiCleanCategory, _ outcome: CleanRowOutcome) -> Cleaned? {
        guard outcome.isComplete else { return nil }
        // Scan-time sizes keep the scan's mark: a row that read "up to 1,1 GB" never becomes an exact "1,1 GB freed".
        let freed = sized(category, outcome.deletedBytes), moved = sized(category, outcome.movedBytes)
        let requested = sized(category, outcome.requestedBytes)
        switch (outcome.deleted > 0, outcome.moved > 0, outcome.requested > 0) {
        case (true, false, false):
            // Nothing is left to bring back after a deletion, so only a recreating tool is named.
            let back = deletedConsequence(category).map { " · \(lowercasedFirst($0))" } ?? ""
            return Cleaned(symbol: "xmark.bin", badge: "Deleted", line: "\(freed) freed\(back)")
        case (false, true, false):
            return Cleaned(symbol: "trash", badge: "In the Trash", line: "\(moved) · stays in the Trash until you empty it")
        case (false, false, true):
            return Cleaned(symbol: "clock", badge: "Requested", line: "\(requested) · macOS frees it later")
        default:
            let parts = [outcome.deleted > 0 ? "\(freed) freed" : nil, outcome.moved > 0 ? "\(moved) in the Trash" : nil,
                         outcome.requested > 0 ? "\(requested) requested" : nil]
            return Cleaned(symbol: "xmark.bin", badge: "Cleaned", line: parts.compactMap { $0 }.joined(separator: " · "))
        }
    }

    /// A row with items left: what was cleaned, and the warning part when something was not (shown with its symbol, in
    /// the warning tone).
    struct Partial: Equatable {
        var cleaned: String?
        var warning: String?
        var spoken: String { [cleaned, warning.map { "warning, \($0)" }].compactMap { $0 }.joined(separator: ", ") }
    }

    static func partial(_ outcome: CleanRowOutcome) -> Partial {
        let ways = [outcome.deleted, outcome.moved, outcome.requested].filter { $0 > 0 }.count
        let how = ways > 1 ? "cleaned" : outcome.deleted > 0 ? "deleted" : outcome.moved > 0 ? "moved to the Trash" : "requested"
        let reason = outcome.reason.map { ": \($0)" } ?? ""
        return Partial(cleaned: outcome.done > 0 ? "\(outcome.done) of \(outcome.total) \(how)" : nil,
                       warning: outcome.notCleaned > 0 ? "\(outcome.notCleaned) not cleaned\(reason)" : nil)
    }

    // MARK: Helpers

    /// "up to 1,1 GB": the value with the category's mark, as its row read before the run.
    private static func sized(_ category: FfiCleanCategory, _ bytes: UInt64) -> String {
        size(category, bytes: bytes).text
    }

    /// `consequence` after a deletion: Trash-only items and unrecoverable ones have nothing to say.
    private static func deletedConsequence(_ category: FfiCleanCategory) -> String? {
        category.comesBack == .trashOnly ? nil : consequence(category, owners: ownerNames(category).count)
    }

    private static func lowercasedFirst(_ text: String) -> String {
        text.prefix(1).lowercased() + text.dropFirst()
    }
}
