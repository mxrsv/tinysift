import Foundation

// A size typed in Search, `40 GB` (widget-board D371): that much free and that much more, each with what Smart Clean would take for it, and
// where to look when Smart Clean is not enough. Rows only: what they open ticks and cleans nothing by itself.

extension SearchCommands {
    /// The goals, then what has the typed words in its own name.
    @MainActor static func goalResults(_ goals: [SpaceGoal], _ goal: SearchCommandSources.Goal, _ sources: SearchCommandSources, others: [SearchItem],
                                       typed: String) -> SearchResults {
        let finds = FindSpaceSwitch.isOn
        let rows = finds ? goals.prefix(1).map { findRow($0.amount, goal) } : goals.map { item($0, goal, sources.smartClean) }
        var sections = [SearchResults.Section(group: .cleanup, items: rows)]
        // The one meant decides whether to look further.
        if !finds, let meant = goals.first, let reading = goal.readings[meant], counts(goal, sources.smartClean), !reading.isFree, !reading.isCovered, reading.target <= goal.total {
            sections.append(.init(group: .elsewhere, items: places(goal, sources)))
        }
        let words = SearchIndex.fold(typed)
        let named = others.filter { $0.names.contains { SearchIndex.fold($0).contains(words) } }
        for group in SearchGroup.allCases {
            let items = named.filter { $0.group == group }.prefix(SearchIndex.itemsPerGroup)
            if !items.isEmpty, !sections.contains(where: { $0.group == group }) { sections.append(.init(group: group, items: Array(items))) }
        }
        return SearchResults(sections: sections.filter { !$0.items.isEmpty })
    }

    /// The one row with `FindSpaceSwitch` on: that much to clean, whichever way it was typed.
    private static func findRow(_ bytes: UInt64, _ goal: SearchCommandSources.Goal) -> SearchItem {
        let title = "Find \(SpaceGoal.words(bytes)) to clean", promise = "You see everything before it goes"
        var item = SearchItem(id: "goal:find", group: .cleanup, mark: .command(.symbol("target")), title: "\(title)…", names: [title], detail: promise,
                              landing: .page(.smartClean), destination: AppState.Screen.smartClean.title, opening: .run(.findSpace(bytes), "Find…"))
        item.about = SearchDetail(title: title, facts: [SearchFact(label: "Free now", value: ResourceFormat.diskSize(goal.free))])
        item.about?.status = bytes > goal.total ? "More than this disk holds" : promise
        return item
    }

    /// Smart Clean's results are this session's, so its sheet has boxes to tick.
    private static func counts(_ goal: SearchCommandSources.Goal, _ clean: SearchCommandSources.SmartClean) -> Bool {
        !goal.needsScan && clean.phase == .results && clean.cleanable && !clean.failed
    }

    private static let openSheet = SearchAction.run(.reviewSmartClean, "Open Smart Clean")

    @MainActor private static func item(_ asked: SpaceGoal, _ goal: SearchCommandSources.Goal, _ clean: SearchCommandSources.SmartClean) -> SearchItem {
        var about = SearchDetail(title: "")
        var item = row(asked, goal, clean, &about)
        item.about = about
        return item
    }

    @MainActor private static func row(_ asked: SpaceGoal, _ goal: SearchCommandSources.Goal, _ clean: SearchCommandSources.SmartClean,
                                       _ about: inout SearchDetail) -> SearchItem {
        let amount = SpaceGoal.words(asked.amount), target = asked.target(free: goal.free), free = ResourceFormat.diskSize(goal.free)
        let more: UInt64? = if case .more(let bytes) = asked { bytes } else { nil }
        let isMore = more != nil
        let title = isMore ? "Free up \(amount) more" : "Make \(amount) free"
        let reading = counts(goal, clean) ? goal.readings[asked] : nil
        var item = SearchItem(id: isMore ? "goal:more" : "goal:free", group: .cleanup, mark: .command(isMore ? .broom : .symbol("target")), title: "\(title)…",
                              names: [title], detail: isMore ? "On top of what is free now" : "\(free) free now", landing: .page(.smartClean),
                              destination: AppState.Screen.smartClean.title, opening: .run(.reviewForGoal(target, more: more), "Review in Smart Clean…"))
        about = SearchDetail(title: title, facts: [SearchFact(label: "Free now", value: free)])

        if target > goal.total {
            about.status = "More than this disk holds"
            about.facts.append(SearchFact(label: "Whole disk", value: ResourceFormat.diskSize(goal.total)))
            item.opening = openSheet
            return item
        }
        if !isMore, goal.free >= target {
            item = SearchItem(id: item.id, group: item.group, mark: .command(.symbol("checkmark")), title: "\(amount) is free already", names: item.names, detail: item.detail,
                              landing: item.landing, destination: item.destination, opening: .run(.type("free up \(typedBack(asked.amount)) more"), "Free Up \(amount) More…"),
                              extra: [openSheet])
            about.title = "\(amount) is free already"
            about.status = "You have room to spare"
            return item
        }
        item.value = isMore ? nil : "\(ResourceFormat.diskSize(target - goal.free)) to go"
        switch clean.phase {
        case .scanning:
            about.status = "Smart Clean is scanning now"
            return item
        case .cleaning:
            about.status = "Smart Clean is cleaning now"
            item.opening = openSheet
            return item
        case .never, .results:
            guard counts(goal, clean) else {
                if clean.waiting {
                    about.status = "A scan starts by itself soon"
                    return item
                }
                let first = clean.phase == .never && !clean.failed
                about.status = first ? "Not scanned yet" : clean.failed ? "The last scan failed" : "The last scan is from before"
                about.note = "A scan only reads. Then you see what to clean."
                item.opening = .run(.scanForGoal(target, more: more), first ? "Scan" : "Scan Again")
                item.extra = [openSheet]
                return item
            }
        }
        item.extra = [.run(.scanForGoal(target, more: more), "Scan Again")]
        guard let reading else {
            about.status = "Open Smart Clean to choose what to clean"
            return item
        }
        tell(reading, of: &item, &about, isMore: isMore)
        return item
    }

    @MainActor private static func tell(_ reading: SpaceGoalReading, of item: inout SearchItem, _ about: inout SearchDetail, isMore: Bool) {
        let found = CleanFigure.amount(reading.whole, mark: reading.mark)
        if isMore { item.value = reading.whole > 0 ? "\(found) found" : nil }
        // Clean would only move it to the Trash, which frees nothing yet.
        let trash = reading.toTrash > 0 ? SearchFact(label: "To the Trash", value: ResourceFormat.diskSize(reading.toTrash), symbol: SmartCleanGroupSymbol.of("trash")) : nil
        let cost = reading.stopsSimulators ? "\(SpaceGoalStrip.systemsCost) " : ""
        if !reading.isCovered {
            about.status = "Smart Clean's suggestion is not enough"
            about.facts.append(SearchFact(label: "Smart Clean frees", value: reading.whole > 0 ? found : "Nothing"))
            about.facts += [trash].compactMap { $0 }
            about.facts.append(SearchFact(label: "Still missing", value: ResourceFormat.diskSize(reading.missing)))
            let rest = "For the rest, look through the places on the left yourself."
            about.note = cost + (reading.trashIsEnough ? "\(SpaceGoalStrip.trashLine)." : reading.trashHelps ? "\(SpaceGoalStrip.trashLine). \(rest)" : rest)
            return
        }
        about.status = "Easiest to get back first"
        about.meter = meter(reading)
        about.facts = reading.groups.prefix(groupsShown).map {
            SearchFact(label: $0.name, value: CleanFigure.amount($0.bytes, mark: $0.mark), symbol: SmartCleanGroupSymbol.of($0.id))
        }
        let more = reading.groups.dropFirst(groupsShown)
        if !more.isEmpty {
            about.facts.append(SearchFact(label: "\(more.count) more", value: ResourceFormat.diskSize(more.reduce(0) { $0.saturatingAdd($1.bytes) }), symbol: "ellipsis"))
        }
        about.note = cost + "Nothing is cleaned from here. You choose in the next step."
    }

    /// The bar ends a little past the goal or what is reached, whichever is further.
    private static func meter(_ reading: SpaceGoalReading) -> SearchMeter {
        let scale = Double(max(reading.target, reading.after)) * 1.08
        let after = CleanFigure.amount(reading.after, mark: reading.mark == .atLeast ? .exact : reading.mark)
        return SearchMeter(now: Double(reading.free) / scale, gain: Double(reading.whole) / scale, goal: Double(reading.target) / scale,
                           from: "\(ResourceFormat.diskSize(reading.free)) now", to: "\(after) after")
    }

    /// What Return puts in the field is read back by `SpaceGoal.parse`, whatever the locale writes, to a thousandth of its unit.
    private static func typedBack(_ bytes: UInt64) -> String {
        let step = Double(SizeUnit.current.diskStep), mega = step * step
        // Three decimals of the largest unit there is one of.
        let (unit, size) = [("TB", mega * mega), ("GB", mega * step), ("MB", mega)].first { Double(bytes) >= $0.1 } ?? ("MB", mega)
        let thousandths = Int((Double(bytes) / size * 1000).rounded())
        var digits = String(String(1000 + thousandths % 1000).dropFirst())
        while digits.hasSuffix("0") { digits.removeLast() }
        // Three digits after the dot would read as a group of thousands.
        if digits.count == 3 { digits += "0" }
        return "\(thousandths / 1000)\(digits.isEmpty ? "" : ".\(digits)") \(unit)"
    }

    @MainActor private static func places(_ goal: SearchCommandSources.Goal, _ sources: SearchCommandSources) -> [SearchItem] {
        var items = goal.places.map { place in
            SearchItem(id: "goal:\(place.screen.rawValue)", group: .elsewhere, mark: .command(place.screen.glyph), title: place.title, names: [place.title],
                       detail: place.found == nil ? "Open it to look" : "From its last scan", value: place.found, landing: .page(place.screen), destination: place.title,
                       opening: .openPage(place.title),
                       about: SearchDetail(title: place.title, facts: place.found.map { [SearchFact(label: "Found", value: $0)] } ?? [],
                                           note: "You choose every item there yourself."))
        }
        if let trash = trashItem(sources) {
            var trash = trash
            trash.group = .elsewhere
            items.insert(trash, at: min(2, items.count))
        }
        return items
    }
}
