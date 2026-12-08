import Foundation

/// What the last completed Clean scan found, kept across launches so the sidebar can say what is waiting before this
/// session scans. Only Smart Clean's round button figure for the current
/// selection (HC27, HC32), its "at least" / "up to" flags and the finish time are kept:
/// never a path, category or item.
struct CleanLastScan: Codable, Equatable, Sendable {
    let bytes: UInt64
    let isLowerBound: Bool
    let finishedAt: Date
    /// A prune-only card is in the figure, so it is "up to"; nil in results kept before this field existed.
    var isUpperBound: Bool? = nil

    /// A floor, a ceiling or neither; a floor wins when both flags are set.
    var mark: CleanSizeMark { isLowerBound ? .atLeast : isUpperBound == true ? .upTo : .exact }

    /// The figure with its bound, `4,38 GB+`, as the sidebar's Smart Clean item and Overview's Cleanup chip show it; nil when nothing was
    /// found.
    var words: String? { bytes == 0 ? nil : mark.write(CleanCopy.bytes(bytes)) }
    /// The sidebar's short form of `words` (`16 GB+`, `SmartCleanBand.sidebarFigure`) while the result is fresh; nil once it is older than
    /// `freshFor` or found nothing, so the row never offers a stale figure.
    func sidebarWords(at now: Date) -> String? {
        guard bytes > 0, standing(at: now) != .stale else { return nil }
        return SmartCleanBand.sidebarFigure(bytes: bytes, mark: mark)
    }
    /// `words` as VoiceOver says it: `at least 4,38 GB`.
    var spokenWords: String? { bytes == 0 ? nil : [mark.spokenLead, CleanCopy.bytes(bytes)].filter { !$0.isEmpty }.joined(separator: " ") }

    static let defaultsKey = "cleanLastScan"
    /// From this much, a fresh result is a reason to open Clean's card in the sidebar.
    static let reasonBytes: UInt64 = 5_000_000_000
    /// After this long a result is too old to offer; the sidebar asks for a new scan instead.
    static let freshFor: TimeInterval = 7 * 24 * 60 * 60

    /// How the sidebar shows Clean when this session has not scanned.
    enum Standing: Equatable { case reason, small, stale }

    func standing(at now: Date) -> Standing {
        if now.timeIntervalSince(finishedAt) > Self.freshFor { return .stale }
        return bytes >= Self.reasonBytes ? .reason : .small
    }

    /// "9 days ago", "1 hour ago": how old the result is. Under a minute reads "just now". From a day on it counts whole
    /// days, never weeks, so the stale capsule says how far past the 7 days the result is.
    func age(at now: Date) -> String {
        let elapsed = now.timeIntervalSince(finishedAt)
        if elapsed < 60 { return "just now" }
        let days = Int(elapsed / Self.day)
        if days >= 1 { return days == 1 ? "1 day ago" : "\(days) days ago" }
        return Self.ageFormatter.localizedString(for: finishedAt, relativeTo: now)
    }

    private static let day: TimeInterval = 24 * 60 * 60

    /// Built once: the sidebar redraws with every refresh.
    nonisolated(unsafe) private static let ageFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        formatter.locale = Locale(identifier: "en_US")
        return formatter
    }()

    /// The line under Clean's idle copy until this session scans: "Last scan: at least 57.3 GB to free · 2 days ago".
    func summary(at now: Date) -> String {
        let bound = isLowerBound ? "at least " : isUpperBound == true ? "up to " : ""
        let found = bytes == 0 ? "nothing to clean" : "\(bound)\(CleanCopy.bytes(bytes)) to free"
        return "Last scan: \(found) · \(age(at: now))"
    }

    /// A missing or unreadable value is no result, never an error.
    static func load(from defaults: UserDefaults) -> CleanLastScan? {
        defaults.data(forKey: defaultsKey).flatMap { try? JSONDecoder().decode(CleanLastScan.self, from: $0) }
    }

    func save(to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.defaultsKey)
    }

    static func forget(from defaults: UserDefaults) { defaults.removeObject(forKey: defaultsKey) }
}

extension CleanState {
    /// HC27, HC32: Smart Clean's round button figure for `ticked`, the sum of the selected cards, from the same pass and sum as the
    /// button, so Last scan, the menu bar and the Dock say what the button says.
    func roundButtonFigure(by ticked: Set<String>, basis: CleanHeadroomBasis? = nil) -> (bytes: UInt64, mark: CleanSizeMark) {
        let basis = basis ?? headroomBasis
        let pass = basis.selection(ticked, in: Set(categories.map(\.id)).subtracting(projectsCategories), groups: SmartCleanCards.groups(basis, smartCards))
        return SmartCleanButton.sum(whole: pass.whole, byGroup: pass.byGroup)
    }
}
