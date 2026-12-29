import Foundation

/// How sure a figure is (CL6), and the one place that writes it (SM4). A measured size has no mark. A floor (`atLeast`: part could
/// not be read) is the figure with a `+` after it: `3,42 GB+`. A ceiling (`upTo`: a tool's own estimate) has the words before it:
/// `up to 3,2 GB`. Both is `about 3,2 GB`. A string goes through `write`; a figure drawn in parts draws `lead`, the parts, then `trail`.
enum CleanSizeMark: String, Codable, Equatable, Sendable {
    case exact, atLeast, upTo, both

    init(unreadable: Bool, upperBound: Bool) {
        switch (unreadable, upperBound) {
        case (true, true): self = .both
        case (true, false): self = .atLeast
        case (false, true): self = .upTo
        case (false, false): self = .exact
        }
    }

    init(_ uncertainty: CleanSizeUncertainty) {
        self.init(unreadable: uncertainty.unreadable, upperBound: uncertainty.upperBound)
    }

    /// A sum is a floor when any part is, a ceiling when any part is.
    static func combined<S: Sequence>(_ marks: S) -> CleanSizeMark where S.Element == CleanSizeMark {
        var unreadable = false
        var upperBound = false
        for mark in marks {
            if mark == .atLeast || mark == .both { unreadable = true }
            if mark == .upTo || mark == .both { upperBound = true }
        }
        return CleanSizeMark(unreadable: unreadable, upperBound: upperBound)
    }

    /// A floor when `partial`, else exact: Monitor's totals some processes could not add to (`34%+`, `1,2 GB+`).
    static func floor(_ partial: Bool) -> CleanSizeMark { partial ? .atLeast : .exact }

    /// The words before the figure: "up to", "about", or nothing.
    var lead: String {
        switch self {
        case .exact, .atLeast: ""
        case .upTo: "up to"
        case .both: "about"
        }
    }

    /// What follows the figure: the `+` of a floor, or nothing.
    var trail: String { self == .atLeast ? Self.trailMark : "" }

    /// An already formatted figure with its mark: "3,42 GB" becomes "3,42 GB+", "up to 3,2 GB" or "about 3,2 GB".
    func write(_ figure: String) -> String {
        (lead.isEmpty ? figure : "\(lead) \(figure)") + trail
    }

    /// What VoiceOver says for a figure a model handed over only as the string `write` made: "3,42 GB+" is "at least 3,42 GB". For a label
    /// whose model keeps no mark; a model that has the mark says `spokenLead` itself.
    static func spoken(written: String) -> String {
        written.hasSuffix(trailMark) ? "at least " + written.dropLast() : written
    }

    static let trailMark = "+"

    /// The words VoiceOver says before the figure (SM6); a floor and a ceiling are spoken as they always were.
    var spokenLead: String {
        switch self {
        case .exact: ""
        case .atLeast: "at least"
        case .upTo: "up to"
        case .both: "incomplete estimate"
        }
    }
}

extension CleanScopeTotals {
    /// How sure `bytes` is (CS3, CL6): a floor when part could not be read, a ceiling when only a tool-pruned cache is left (`pruneBytes` is then
    /// the figure, an upper bound); no mark when measured. Overlapping paths counted once leave the figure exact (HC30, FG5).
    var mark: CleanSizeMark {
        if bytes == 0, pruneBytes > 0 { return .upTo }
        return isFloor ? .atLeast : .exact
    }
}

/// What a row knows about its scan (CR4). There is no out-of-date state: a scan replaces its own categories and every
/// other result stays current (SN2, SN5).
enum CleanUnitState: Equatable, Sendable {
    case notScanned, scanning, results, nothingFound, noPermission, skipped, reportOnly
    /// Asked for while another scan or a clean runs; it starts when that ends (SN6).
    case waiting
    /// The scan ran and failed: not the same as nothing found. A missing tool stays nothing found (T0), with its reason on the row.
    case failed
}

/// One large figure, split so the view can set the unit smaller and the mark dimmer: "9.83", "GB", with the mark's `lead` and `trail`.
struct CleanFigure: Equatable, Sendable {
    let mark: CleanSizeMark
    let value: String
    let unit: String

    init(bytes: UInt64, mark: CleanSizeMark = .exact) {
        // "9,83 GB" splits at its last space (a no-break one too), so a locale's own separators stay in the value.
        let text = Self.sizeText(bytes)
        if let space = text.lastIndex(where: \.isWhitespace) {
            value = String(text[..<space])
            unit = String(text[text.index(after: space)...])
        } else {
            value = text
            unit = ""
        }
        self.mark = mark
    }

    var lead: String { mark.lead }
    var trail: String { mark.trail }

    /// The value and unit without the mark: "3,42 GB".
    var measure: String { [value, unit].filter { !$0.isEmpty }.joined(separator: " ") }
    /// The whole figure as one string: "3,42 GB+", "up to 3,2 GB".
    var text: String { mark.write(measure) }

    var spoken: String {
        [mark.spokenLead, value, unit].filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// "26.7 GB"; nothing at all reads "0 KB", as the mock does, not "0 bytes".
    static func sizeText(_ bytes: UInt64) -> String { bytes == 0 ? "0 \(ResourceFormat.kb)" : CleanCopy.bytes(bytes) }

    static func amount(_ bytes: UInt64, mark: CleanSizeMark) -> String {
        mark.write(sizeText(bytes))
    }

    /// The first half of a partly selected figure, the one form every sheet writes: the unit is said once when both halves share it
    /// (`4.3` of 12.7 GB) and on both when they do not (`640 MB` of 3.2 GB). A half that carries a mark keeps its unit, since the mark
    /// is written around the whole size (`4.3 GB+`).
    static func part(_ part: CleanFigure, of whole: CleanFigure) -> String {
        part.unit == whole.unit && part.mark == .exact && whole.mark == .exact ? part.value : part.text
    }
}

/// What a run did to an item or a whole row, said once where its size was (CS5): a neutral badge.
enum CleanDoneBadge: String, Equatable, Sendable {
    case deleted = "Deleted"
    case inTheTrash = "In the Trash"
    case alreadyRemoved = "Already removed"
    /// A simulator runtime's removal was handed to its tool; macOS frees the space later, so it is never called deleted.
    case requested = "Requested"
}
