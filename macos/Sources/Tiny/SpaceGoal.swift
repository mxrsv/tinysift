import Foundation
import Observation
import TinyEngine

// The space goal (widget-board D371): `40 GB` typed in Search, and what of Smart Clean's results would reach it. Core picks
// (`clean_goal`, docs/internals/clean.md#the-space-goal); this file reads what was typed, asks, and puts core's answer beside the ticks. It
// ticks nothing: the Smart Clean sheet's own Add does, when it is pressed.
//
// Public API
//   SpaceGoalSwitch.isOn         on in development and canary builds only, until the maintainer turns it on for release
//   SpaceGoal                    so much free in all, or so much more than now
//   SpaceGoal.parse(_:)          the goals a query names, the meant one first; nil when it names none
//   SpaceGoalReading             what the ticks free, what the suggestion adds, and whether that reaches the goal
//   SpaceGoalState               core's last answers, kept while the scan they are from stands
//   SpaceGoalStrip               the sheet's line for a goal: how far the ticks reach, and what Add would tick

/// Off for release (`DevFlags`). Checks set `override`.
enum SpaceGoalSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.spaceGoal) }
}

enum SpaceGoal: Hashable, Sendable {
    /// This much free in all.
    case free(UInt64)
    /// This much on top of what is free now.
    case more(UInt64)

    var amount: UInt64 {
        switch self {
        case .free(let bytes), .more(let bytes): bytes
        }
    }

    /// The free space that meets it.
    func target(free: UInt64) -> UInt64 {
        switch self {
        case .free(let bytes): bytes
        case .more(let bytes): free.saturatingAdd(bytes)
        }
    }

    func gap(free: UInt64) -> UInt64 {
        let target = target(free: free)
        return target > free ? target - free : 0
    }

    // MARK: What was typed

    private static let lead: Set<String> = ["i", "need", "want", "get", "give", "make", "me", "have", "to", "at", "least", "about", "another", "extra", "free", "up", "clean",
                                            "clear", "delete", "remove", "save", "reclaim", "recover"]
    private static let tail: Set<String> = ["free", "more", "extra", "of", "space", "disk", "storage", "available", "left", "on", "my", "the", "mac", "please"]
    /// A verb or a word that means on top of what is free now; `40 GB free` names a total.
    private static let adds: Set<String> = ["another", "extra", "free", "clean", "clear", "delete", "remove", "save", "reclaim", "recover"]
    private static let units: [String: Int] = [
        "mb": 2, "mib": 2, "megabyte": 2, "megabytes": 2, "g": 3, "gb": 3, "gib": 3, "gig": 3, "gigs": 3, "gigabyte": 3, "gigabytes": 3, "gibibyte": 3, "gibibytes": 3,
        "tb": 4, "tib": 4, "terabyte": 4, "terabytes": 4, "tebibytes": 4,
    ]

    /// Both readings of `40 GB`, the meant one first: that much free, or that much more. A number with no unit is no goal (`8080` is a
    /// port), and any other word (`40 GB model`) leaves the query to what has that name. The unit counts as the app's own sizes do
    /// (`SizeUnit`), so the goal is written back as it was typed.
    static func parse(_ query: String) -> [SpaceGoal]? {
        var words: [String] = []
        // `40gb` is two words.
        for word in SearchIndex.fold(query).split(whereSeparator: \.isWhitespace) {
            if let first = word.first, first.isNumber, let cut = word.firstIndex(where: \.isLetter) {
                words += [String(word[..<cut]), String(word[cut...])]
            } else {
                words.append(String(word))
            }
        }
        guard let at = words.firstIndex(where: { $0.first?.isNumber == true }), at + 1 < words.count, let power = units[words[at + 1]],
              let value = number(words[at]) else { return nil }
        let before = words[..<at], after = words[(at + 2)...]
        guard before.allSatisfy(lead.contains), after.allSatisfy(tail.contains) else { return nil }
        let bytes = value * pow(Double(SizeUnit.current.diskStep), Double(power))
        // More than any Mac holds, or less than a size is written in, is a slip.
        guard bytes >= 1_000_000, bytes < 1e15 else { return nil }
        let amount = UInt64(bytes.rounded())
        let more = !adds.isDisjoint(with: before) || after.contains("more") || after.contains("extra")
        return more ? [.more(amount), .free(amount)] : [.free(amount), .more(amount)]
    }

    /// `1.5` and `1,5`; a comma or a dot before three digits groups them (`1,000`), unless a zero leads.
    private static func number(_ text: String) -> Double? {
        guard text.allSatisfy({ $0.isASCII && $0.isNumber || $0 == "." || $0 == "," }) else { return nil }
        let parts = text.split(omittingEmptySubsequences: false) { $0 == "." || $0 == "," }.map(String.init)
        guard parts.allSatisfy({ !$0.isEmpty }) else { return nil }
        if parts.count == 1 { return Double(parts[0]) }
        if parts.dropFirst().allSatisfy({ $0.count == 3 }), parts[0] != "0", parts[0].count <= 3 { return Double(parts.joined()) }
        return parts.count == 2 ? Double(parts[0] + "." + parts[1]) : nil
    }

    /// `40 GB`, `1.5 TB`: a goal keeps no empty decimal, as it was typed without one.
    static func words(_ bytes: UInt64, locale: Locale = .autoupdatingCurrent) -> String {
        let text = ResourceFormat.diskSize(bytes, locale: locale)
        let empty = (locale.decimalSeparator ?? ".") + ResourceFormat.decimal(0, digits: 0, locale: locale)
        guard let space = text.lastIndex(where: \.isWhitespace), text[..<space].hasSuffix(empty) else { return text }
        return String(text[..<space].dropLast(empty.count)) + text[space...]
    }
}

/// What Smart Clean's results do for a goal, from the ticks as they stand and core's pick beside them.
struct SpaceGoalReading: Equatable, Sendable {
    struct Group: Equatable, Sendable, Identifiable {
        let id: String
        let name: String
        let bytes: UInt64
        var mark = CleanSizeMark.exact
        /// The suggestion ticks more of it.
        var suggested = false
    }

    let target: UInt64
    let free: UInt64
    /// What Clean frees as it is ticked now: deleted for good, or asked of macOS. What goes to the Trash frees nothing yet.
    var ticked: UInt64 = 0
    /// The same with the suggestion ticked too.
    var whole: UInt64 = 0
    var mark = CleanSizeMark.exact
    var tickedMark = CleanSizeMark.exact
    /// What the suggestion ticks, beyond the ticks; empty when they reach the goal, or there is nothing more.
    var adds: Set<String> = []
    /// What `whole` is made of, largest first.
    var groups: [Group] = []
    /// What the ticks only move to the Trash.
    var toTrash: UInt64 = 0
    /// Deleted things go to the Trash first (Settings), so core counts nothing toward a goal.
    var usesTrash = false
    /// The suggestion holds a simulator system that simulators use.
    var stopsSimulators = false

    var isFree: Bool { free >= target }
    var reach: UInt64 { free.saturatingAdd(ticked) }
    var after: UInt64 { free.saturatingAdd(whole) }
    var isReached: Bool { reach >= target }
    var isCovered: Bool { after >= target }
    var missing: UInt64 { target > after ? target - after : 0 }
    var added: UInt64 { whole > ticked ? whole - ticked : 0 }
    /// Emptying the Trash is all that is left to do; otherwise it is only part of it.
    var trashIsEnough: Bool { toTrash > 0 && toTrash >= missing }
    var trashHelps: Bool { toTrash > 0 || usesTrash }
    var suggested: [Group] { groups.filter(\.suggested) }

    /// `picks`: core's answer, in its order; only as many as the goal still needs are suggested. The figures are the sheet's own split of the same items, so a goal never promises what Clean would not take.
    @MainActor static func make(clean: CleanState, target: UInt64, free: UInt64, picks: [String]) -> SpaceGoalReading {
        let basis = clean.cachedHeadroomBasis, scope = clean.smartScanSet
        func split(_ ids: Set<String>) -> (items: Set<String>, split: HeroFigures.CleanSplit) {
            let removal = basis.selection(ids, in: scope).whole
            return (removal.candidateIDs, SmartCleanSelectedToClean.split(removal: removal, clean: clean))
        }
        func frees(_ split: HeroFigures.CleanSplit) -> UInt64 { split.toFree.saturatingAdd(split.requested) }
        func mark(_ split: HeroFigures.CleanSplit) -> CleanSizeMark {
            .combined([split.toFree > 0 ? CleanSizeMark(split.freeUncertainty) : .exact, split.requested > 0 ? CleanSizeMark(split.requestedUncertainty) : .exact])
        }
        let ticks = clean.ticksAsShown, now = split(ticks)
        var reading = SpaceGoalReading(target: target, free: free, ticked: frees(now.split))
        reading.toTrash = now.split.toTrash
        reading.tickedMark = mark(now.split)
        reading.usesTrash = clean.deleteMode == .trash
        // Ticks that reach it are enough, whatever core would have taken instead.
        let more = reading.isReached ? [] : picks.filter { !ticks.contains($0) }
        // The shortest start of core's list that gets there, or all of it: a longer one never frees less.
        var low = 0, high = more.count
        while low < high {
            let middle = (low + high) / 2
            if free.saturatingAdd(frees(split(ticks.union(more[..<middle])).split)) >= target { high = middle } else { low = middle + 1 }
        }
        let extra = Set(more[..<low])
        let all = extra.isEmpty ? now : split(ticks.union(extra))
        reading.whole = frees(all.split)
        reading.mark = mark(all.split)
        reading.adds = all.items.intersection(extra)
        let members = SmartCleanCards.groups(basis, clean.smartCards)
        reading.groups = clean.smartCards.compactMap { entry in
            let held = all.items.intersection(members[entry.card.id] ?? [])
            guard !held.isEmpty else { return nil }
            let part = split(held).split
            guard frees(part) > 0 else { return nil }
            return Group(id: entry.card.id, name: CleanCatalog.cardNames[entry.card.id] ?? entry.card.title, bytes: frees(part), mark: mark(part),
                         suggested: !held.isDisjoint(with: reading.adds))
        }
        .sorted { ($1.bytes, $0.name) < ($0.bytes, $1.name) }
        reading.stopsSimulators = clean.categories.contains { $0.candidates.contains { reading.adds.contains($0.id) && FoundMore.isUsedSystem($0) } }
        return reading
    }
}

/// Core's answers to the goals asked last. An answer from an earlier scan is none.
@MainActor @Observable final class SpaceGoalState {
    private struct Answer {
        let picks: [String]
        let discovery: Int
    }

    private var answers: [SpaceGoal: Answer] = [:]

    /// What the answer depends on: a change of it asks again. Free space counts in steps, as it moves all the time.
    struct Key: Hashable {
        let goals: [SpaceGoal]
        let discovery: Int
        let selection: Int
        let ready: Bool
        let trash: Bool
        /// A Kept rule being saved leaves core unable to say; what a rule holds, or another page removed, is no longer there to suggest.
        let busy: Bool
        let out: Set<String>
        let step: UInt64?
    }

    static let step: UInt64 = 100_000_000

    static func key(_ goals: [SpaceGoal], free: UInt64?, clean: CleanState) -> Key {
        // Read, so a view that holds the key follows the ticks: the version alone is not observed.
        _ = clean.selection
        return Key(goals: goals, discovery: clean.discoveryVersion, selection: clean.selectionVersion, ready: clean.phase == .ready, trash: clean.deleteMode == .trash,
                   busy: clean.isBusy, out: clean.protection.heldIDs.union(clean.goneIDs), step: free.map { $0 / step })
    }

    func picks(for goal: SpaceGoal, in clean: CleanState) -> [String]? {
        answers[goal].flatMap { $0.discovery == clean.discoveryVersion ? $0.picks : nil }
    }

    /// Asks core about each goal and keeps only these. One it cannot answer stays unanswered: nothing is suggested then.
    func ask(_ goals: [SpaceGoal], free: UInt64?, clean: CleanState) async {
        answers = answers.filter { goals.contains($0.key) }
        guard let free, clean.phase == .ready else { return }
        for goal in goals {
            let discovery = clean.discoveryVersion
            let now = SpaceGoalReading.make(clean: clean, target: goal.target(free: free), free: free, picks: [])
            // What the ticks leave, by the sheet's own figure, and a step more: free space moves without a new question. The reading takes only
            // what it needs of the answer.
            let wanted = now.target.saturatingAdd(Self.step)
            let picks = now.reach >= wanted ? [] : await clean.goalPicks(gap: wanted - now.reach)
            guard !Task.isCancelled else { return }
            answers[goal] = picks.flatMap { discovery == clean.discoveryVersion ? Answer(picks: $0, discovery: discovery) : nil }
        }
    }
}

extension CleanState {
    /// What core would take to free `gap` bytes beyond the ticks, of what one click on each listed group would tick, so it never names an
    /// item that asks for a tick of its own. What a scan ticks ahead, or an app or a build makes again, comes first; what the app leaves
    /// to a look of its own (the added groups, Android's SDK) comes only after all of it, and a system simulators use last. In core's order; nil when core cannot say now.
    func goalPicks(gap: UInt64) async -> [String]? {
        guard phase == .ready, !isBusy, error?.needsRescan != true else { return nil }
        let basis = cachedHeadroomBasis, results = SmartCleanRefreshResults.make(clean: self)
        let entries = Dictionary(smartCards.map { ($0.card.id, $0) }, uniquingKeysWith: { first, _ in first })
        let looked = Set(categories.filter { $0.comesBack == .redownload && !CleanCatalog.tickedAhead.contains($0.id) }.flatMap { $0.candidates.map(\.id) })
        let never = Set(categories.filter { Self.neverSuggested.contains($0.id) }.flatMap { $0.candidates.map(\.id) })
        var first = Set<String>(), last = Set<String>()
        for row in results.rows where row.groupClick != .nothing {
            guard let entry = entries[row.id] else { continue }
            let click = basis.cardClick(in: Set(entry.card.categoryIDs), part: entry.part).subtracting(ticksAsShown).subtracting(never)
            if row.skipsSelectAll { last.formUnion(click) } else { first.formUnion(click.subtracting(looked)); last.formUnion(click.intersection(looked)) }
        }
        let used = last.intersection(categories.flatMap(\.candidates).filter(FoundMore.isUsedSystem).map(\.id))
        guard !first.isEmpty || !last.isEmpty else { return [] }
        guard let answer = try? await goalAnswer(gap: gap, ticked: first.sorted(), among: last.subtracting(used).sorted()) else { return nil }
        guard answer.shortfallBytes > 0, !used.isEmpty else { return answer.candidateIds }
        guard let more = try? await goalAnswer(gap: answer.shortfallBytes, ticked: [], among: used.sorted()) else { return nil }
        return answer.candidateIds + more.candidateIds
    }

    /// Old Node versions take the npm packages installed in them along for good, and the Gatekeeper history frees next to nothing.
    private static let neverSuggested: Set<String> = ["nvm-versions", "quarantine"]
}

// MARK: The sheet's line

/// The Smart Clean sheet's line for a goal, over its list.
struct SpaceGoalStrip: Equatable {
    enum Mark: Equatable { case goal, reached }

    let mark: Mark
    let title: String
    let line: String
    /// What Add ticks; nil when the ticks reach the goal or nothing more would help.
    var add: Set<String>?
    var button: String?
    /// The groups Add ticks something of: their rows are lit.
    var lit: Set<String> = []

    /// `answered` is false until core has said what else there is: the line then says only how far the ticks reach.
    /// `more`: what was asked for on top of the free space then, which the total alone would not show.
    static func make(_ reading: SpaceGoalReading, answered: Bool, more: UInt64? = nil) -> SpaceGoalStrip {
        let goal = SpaceGoal.words(reading.target), asked = more.map { " (\(SpaceGoal.words($0)) more than before)" } ?? ""
        let yours = "Your goal is \(goal)\(asked)"
        if reading.isFree { return SpaceGoalStrip(mark: .reached, title: "\(SpaceGoal.words(reading.free)) is free already", line: yours) }
        // An upper estimate may fall short.
        func verb(_ mark: CleanSizeMark, _ sure: String, _ unsure: String) -> String { mark == .upTo || mark == .both ? unsure : sure }
        let reaches = verb(reading.tickedMark, "Reaches", "Could reach"), would = verb(reading.mark, "would", "could")
        if reading.isReached {
            return SpaceGoalStrip(mark: .reached, title: "\(reaches) \(ResourceFormat.diskSize(reading.reach)) free", line: yours)
        }
        let title = "\(reaches) \(ResourceFormat.diskSize(reading.reach)) of \(goal) free\(asked)"
        guard answered else { return SpaceGoalStrip(mark: .goal, title: title, line: yours) }
        guard !reading.adds.isEmpty, reading.added > 0 else {
            return SpaceGoalStrip(mark: .goal, title: title, line: rest(reading))
        }
        let names = list(reading.suggested.map(\.name))
        var line = reading.isCovered ? "\(names) \(would) cover the rest" : "\(names) \(would) bring it to \(ResourceFormat.diskSize(reading.after))"
        if reading.stopsSimulators { line += ". \(systemsCost)" }
        return SpaceGoalStrip(mark: .goal, title: title, line: line, add: reading.adds, button: "Add \(ResourceFormat.diskSize(reading.added))",
                              lit: Set(reading.suggested.map(\.id)))
    }

    /// Named, since other groups may stand beside them.
    static let systemsCost = "Xcode downloads simulator systems again. \(FoundMore.simulatorsStop)"
    static let elsewhere = "Look in Large Files and Projects for the rest"
    static let trashLine = "What moves to the Trash frees space once you empty it"

    private static func rest(_ reading: SpaceGoalReading) -> String {
        if reading.trashIsEnough { return trashLine }
        return reading.trashHelps ? "\(trashLine). \(elsewhere)" : elsewhere
    }

    /// `Simulators`, `Simulators and Homebrew`, `Simulators and 2 more`.
    private static func list(_ names: [String]) -> String {
        switch names.count {
        case 0: "More"
        case 1: names[0]
        case 2: "\(names[0]) and \(names[1])"
        default: "\(names[0]) and \(names.count - 1) more"
        }
    }
}

extension AppState {
    /// The startup disk as its tile reads it; nil before a reading.
    var diskNow: (free: UInt64, total: UInt64)? {
        guard let capacity = storage.diskCapacity ?? machine?.disk, capacity.totalBytes > 0 else { return nil }
        return (min(capacity.availableBytes, capacity.totalBytes), capacity.totalBytes)
    }

    /// The sheet's line for the goal it was opened with; nil with the switch off, before a disk reading, and while there is no list to tick.
    func spaceGoalStrip(target: UInt64, more: UInt64?) -> SpaceGoalStrip? {
        guard SpaceGoalSwitch.isOn, smartCleanFolder == nil, clean.phase == .ready, clean.error?.needsRescan != true, let free = diskNow?.free else { return nil }
        let picks = spaceGoal.picks(for: .free(target), in: clean)
        return SpaceGoalStrip.make(.make(clean: clean, target: target, free: free, picks: picks ?? []), answered: picks != nil, more: more)
    }

    /// Add pressed: ticks what the line named, and starts nothing.
    func addForSpaceGoal(_ ids: Set<String>) {
        guard CleanReviewPanelModel.lockReason(clean) == nil else { return }
        clean.setTicks(of: ids, to: ids)
    }

    /// Smart Clean's scan, its sheet then open at the goal.
    func scanForSpaceGoal(target: UInt64, more: UInt64?) {
        boardScanSmartClean()
        if case .review(.top) = boardSheet, smartCleanFolder == nil { boardSheet = .review(.goal(target, more: more)) }
    }

    /// What Search says of goals: the disk, core's answers so far, and where else space is.
    func searchSpaceGoal(now: Date, goals: [SpaceGoal]) -> SearchCommandSources.Goal? {
        guard SpaceGoalSwitch.isOn, let disk = diskNow else { return nil }
        var held = SearchCommandSources.Goal(free: disk.free, total: disk.total)
        held.needsScan = clean.error?.needsRescan == true
        if clean.phase == .ready, !held.needsScan {
            for goal in goals {
                guard let picks = spaceGoal.picks(for: goal, in: clean) else { continue }
                held.readings[goal] = .make(clean: clean, target: goal.target(free: disk.free), free: disk.free, picks: picks)
            }
        }
        held.places = [Screen.largeFiles, .projects, .duplicates].filter(listedScreens.contains).map { screen in
            let kept = foundTotals[screen.rawValue].flatMap { $0.bytes > 0 && $0.standing(at: now) != .stale ? $0 : nil }
            return .init(screen: screen, title: title(of: screen), found: kept.map { CleanFigure.amount($0.bytes, mark: $0.mark) })
        }
        return held
    }
}
