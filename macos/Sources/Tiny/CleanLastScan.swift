import Foundation

/// What the last completed Clean scan found, kept across launches so the sidebar can say what is waiting before this
/// session scans and Overview can draw its map and lists after a relaunch (spec 2026-12-08-overview-dashboard D17). Kept: Smart
/// Clean's round button figure for the current selection (HC27, HC32), its "at least" / "up to" flags, the finish time, and each
/// Smart Clean card's id with its found and ticked bytes, written at the same moments as the figure: never a path or an item.
struct CleanLastScan: Codable, Equatable, Sendable {
    let bytes: UInt64
    let isLowerBound: Bool
    let finishedAt: Date
    /// A prune-only card is in the figure, so it is "up to"; nil in results kept before this field existed.
    var isUpperBound: Bool? = nil
    /// Each Smart Clean card with something found, largest first, as the figure counted it; nil in results kept before this field
    /// existed (they decode as the figure alone) and in the sidebar's per-page totals.
    var cards: [Card]? = nil
    /// What open apps held, part of the found figure; nil when nothing was.
    var held: UInt64? = nil

    /// One Smart Clean card at the last scan: `found` is its part of the found figure (`SmartCleanCard.foundBytes`), `ticked` its part
    /// of the round button's figure, from the same pass as `bytes`.
    struct Card: Codable, Equatable, Sendable {
        let id: String
        let found: UInt64
        let ticked: UInt64
        /// The found figure's bound; nil reads exact.
        var foundMark: CleanSizeMark? = nil
        /// Set when no build restores what Project Output held.
        var noBuild: NoBuildRestores? = nil
    }

    /// Everything Smart Clean found, ticked or not, with what open apps hold beside a group: its tile's figure. A result kept before cards
    /// were has the ticked part alone. A group with only a ceiling proves no amount, so beside measured groups it is left out and the rest is a
    /// floor: one such group must not hide what the others hold.
    var found: CleanFound {
        guard let cards else { return CleanFound(bytes: bytes, mark: mark) }
        let measured = cards.filter { $0.foundMark != .upTo }
        let counted = measured.isEmpty ? cards : measured
        return CleanFound(bytes: counted.reduce(cards.isEmpty ? 0 : held ?? 0) { $0.saturatingAdd($1.found) },
                          mark: .combined(counted.map { $0.foundMark ?? .exact } + (counted.count < cards.count ? [.atLeast] : [])))
    }

    /// The kept cards while the result is fresh, nil when it is stale or was kept before cards were (Overview then draws as never scanned).
    func freshCards(at now: Date) -> [Card]? { standing(at: now) == .stale ? nil : cards }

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

    /// The result less the groups `ids`; nil when nothing says what of it is theirs: it was kept before groups were, or open apps held
    /// part of it, which is one figure for every group.
    func without(_ ids: Set<String>) -> CleanLastScan? {
        guard let cards, held == nil else { return nil }
        let left = cards.filter { !ids.contains($0.id) }
        return CleanLastScan(bytes: left.reduce(0) { $0.saturatingAdd($1.ticked) }, isLowerBound: isLowerBound, finishedAt: finishedAt,
                             isUpperBound: isUpperBound, cards: left)
    }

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
    func age(at now: Date) -> String { Self.age(of: finishedAt, at: now) }

    /// The same words for any moment: the board's Result sheet says how old its run is with them.
    static func age(of moment: Date, at now: Date) -> String {
        let elapsed = now.timeIntervalSince(moment)
        if elapsed < 60 { return "just now" }
        let days = Int(elapsed / day)
        if days >= 1 { return days == 1 ? "1 day ago" : "\(days) days ago" }
        return ageFormatter.localizedString(for: moment, relativeTo: now)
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

/// A size a scan found, with its bound.
struct CleanFound: Equatable, Sendable {
    let bytes: UInt64
    var mark: CleanSizeMark = .exact

    /// `at least 4.4 GB` in a sentence; nil when it is nothing or only a ceiling, which proves no amount.
    func words(_ write: (UInt64) -> String) -> String? {
        guard bytes > 0, mark != .upTo else { return nil }
        return (mark == .atLeast ? "at least " : mark == .both ? "about " : "") + write(bytes)
    }

    /// What a notice says a scan found. `ready` is the part that starts ticked; when more was found both are said, as Smart Clean's tile
    /// does, so a notice never says less than the sheet its click opens. Nil when neither proves an amount.
    static func sentence(ready: CleanFound, found: CleanFound?, write: (UInt64) -> String) -> String? {
        let all = (found ?? ready).words(write)
        guard let part = ready.words(write) else { return all.map { "Found \($0) to look at." } }
        guard let all, let found, found.bytes > ready.bytes, all != part else { return "Found \(part) you can clean." }
        return "Found \(all), \(part) ready to clean."
    }
}

extension CleanState {
    /// HC27, HC32: Smart Clean's round button figure for `ticked`, the sum of the selected cards, from the same pass and sum as the
    /// button, so Last scan, the menu bar and the Dock say what the button says.
    func roundButtonFigure(by ticked: Set<String>, basis: CleanHeadroomBasis? = nil) -> (bytes: UInt64, mark: CleanSizeMark) {
        let pass = roundButtonPass(by: ticked, basis: basis ?? headroomBasis)
        return SmartCleanButton.sum(whole: pass.whole, byGroup: pass.byGroup)
    }

    /// The result Last scan keeps for `ticked` (D17): the round button's figure and each found card's found and ticked bytes, the ticked
    /// ones from the same pass, so the cards' ticked bytes add up to the figure unless something is ticked outside every card.
    func lastScanRecord(by ticked: Set<String>, basis: CleanHeadroomBasis? = nil, finishedAt: Date) -> CleanLastScan {
        let basis = basis ?? headroomBasis
        let pass = roundButtonPass(by: ticked, basis: basis)
        let figure = SmartCleanButton.sum(whole: pass.whole, byGroup: pass.byGroup)
        let cards = SmartCleanCards.make(clean: self, basis: basis).cards.compactMap { card -> CleanLastScan.Card? in
            let (tickedBytes, tickedMark) = pass.byGroup[card.id].map { CleanCardsAdapter.amount($0) } ?? (0, .exact)
            // A group that counts only once ticked is kept for what `ticked` takes of it, which may not be the selection its card was drawn with.
            let (found, mark) = card.isInUse || card.countsOnlyTicks ? (tickedBytes, tickedMark) : (card.availableBytes, card.available.mark)
            guard found > 0 else { return nil }
            return CleanLastScan.Card(id: card.id, found: found, ticked: tickedBytes, foundMark: mark == .exact ? nil : mark, noBuild: card.noBuild)
        }
        let held = FoundMore.heldBytes(in: self)
        return CleanLastScan(bytes: figure.bytes, isLowerBound: figure.mark == .atLeast, finishedAt: finishedAt,
                             isUpperBound: figure.mark == .upTo ? true : nil, cards: cards, held: held > 0 ? held : nil)
    }

    private func roundButtonPass(by ticked: Set<String>, basis: CleanHeadroomBasis) -> (whole: CleanRemoval, byGroup: [String: CleanScopeTotals]) {
        basis.selection(ticked, in: Set(categories.map(\.id)).subtracting(projectsCategories).subtracting(hiddenCategories), groups: SmartCleanCards.groups(basis, smartCards))
    }
}
