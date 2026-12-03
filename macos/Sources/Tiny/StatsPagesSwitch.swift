import Foundation

/// A region of the stats pages by role: one page, or the search modal with its sidebar field.
enum StatsRegion: String, CaseIterable, Sendable {
    case overview, cpu, ram, agents, search
}

/// The stats pages by role are on in every build: `built` holds every region and the earlier pages stay compiled,
/// routed to only when a test turns a region off.
enum StatsPagesSwitch {
    /// What a build turns on: every region.
    static let built = Set(StatsRegion.allCases)

    /// Every agent row draws the tool's geometric mark instead of the generic `>_` glyph.
    static let replacesAgentGlyph = true

    /// The CPU or RAM list drops its own search field (SR6, SP18): search lives in the modal. Only while the modal is on and the
    /// page's own region is on, so a 0.5.1 list keeps its field and its ⌘F (AC-S11). `regions` is `built` for a view that has no
    /// `AppState`.
    static func removesListSearch(of page: ResourcePage, regions: Set<StatsRegion> = built) -> Bool {
        regions.contains(.search) && regions.contains(page == .cpu ? .cpu : .ram)
    }

    /// The Agents symbol of the sidebar and the menu bar popover's rail, which follows the sidebar (SB2; open question 8, settled by
    /// SP42): the `Nodes` shape where the Agents region is on. 0.5.1's `terminal` is a command line's symbol, not an agent's.
    static var agentsSymbol: String { built.contains(.agents) ? nodesSymbol : "terminal" }

    /// The candidate for the mock's `Nodes` (three joined nodes); the owner picks at the eye pass.
    static let nodesSymbol = "point.3.connected.trianglepath.dotted"
}

extension AppState.Screen {
    /// The region whose new page replaces this screen's; nil for a screen this work leaves alone. Search has no screen: it
    /// is the sidebar's field and the ⌘F modal.
    var statsRegion: StatsRegion? {
        switch self {
        case .overview: .overview
        case .cpu: .cpu
        case .memory: .ram
        case .agents: .agents
        case .network, .battery, .clean, .storage, .apps, .cachesLogs, .developer, .filesTrash, .smartClean, .largeFiles, .browsers: nil
        }
    }
}

extension AppState {
    /// The region is on in this build, or in a check that turned it on.
    func shows(_ region: StatsRegion) -> Bool { statsRegions.contains(region) }

    /// The region whose new page the window draws for `screen`; nil keeps that screen's 0.5.1 page.
    func statsPage(for screen: Screen) -> StatsRegion? {
        guard let region = screen.statsRegion, shows(region) else { return nil }
        return region
    }

    /// The new page for the screen showing now, if its region is on (`ProcessesView` routes on it).
    var newStatsPage: StatsRegion? { statsPage(for: screen) }

    /// ⌘F opens the search modal from any page while search is on (SR3), except on a 0.5.1 CPU or RAM list whose region is still
    /// off: that list keeps its own field and ⌘F, so one key never has two owners.
    var searchOwnsCommandF: Bool {
        guard shows(.search) else { return false }
        if let region = screen.statsRegion, region == .cpu || region == .ram, !shows(region) { return false }
        return true
    }
}
