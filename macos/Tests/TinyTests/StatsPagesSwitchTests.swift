import Foundation

/// The stats pages' switch: every build turns every region on, a screen routes to its new page only while its own region
/// is on, and every build draws each tool's geometric mark in place of the generic `>_` glyph.
@MainActor enum StatsPagesSwitchTests {
    static func run() throws {
        try everyBuildTurnsEveryRegionOn()
        try eachScreenRoutesByItsOwnRegion()
        try commandFHasOneOwner()
        try aReleaseDrawsTheLogosAsDevelopmentDoes()
        print("PASS: 4 stats pages switch checks (every region on in a release, routing per region, ⌘F owner, release glyph)")
    }

    private static func everyBuildTurnsEveryRegionOn() throws {
        // The checks compile without TINY_SNAPSHOTS, as `--distribution` does, so this binary is the release path.
        try check(StatsPagesSwitch.built == Set(StatsRegion.allCases), "a release turns every region on")
        let state = AppState()
        try check(state.statsRegions == StatsPagesSwitch.built, "a new state follows the build")
        let routed = AppState.Screen.allCases.compactMap { screen in state.statsPage(for: screen).map { (screen, $0) } }
        try check(routed.map(\.0) == [.overview, .agents, .cpu, .memory], "Overview, Agents, CPU and RAM route to their new pages")
        try check(routed.map(\.1) == [.overview, .agents, .cpu, .ram], "each to its own region")
        for screen: AppState.Screen in [.network, .battery, .clean, .storage, .apps, .smartClean, .cachesLogs, .developer, .filesTrash] {
            try check(state.statsPage(for: screen) == nil, "\(screen.rawValue) is not part of this work")
        }
        try check(state.shows(.search), "search has no screen but is on")
    }

    private static func eachScreenRoutesByItsOwnRegion() throws {
        let state = AppState()
        // Each screen follows its own member only, so one region can be on without the others.
        state.statsRegions = Set(StatsRegion.allCases).subtracting([.cpu])
        state.screen = .cpu
        try check(state.newStatsPage == nil, "CPU without its region keeps its page")
        state.screen = .memory
        try check(state.newStatsPage == .ram, "RAM keeps its own region")
        state.statsRegions = [.agents]
        state.screen = .agents
        try check(state.newStatsPage == .agents, "Agents alone routes")
        state.screen = .overview
        try check(state.newStatsPage == nil, "Overview without its region keeps its page")
    }

    private static func commandFHasOneOwner() throws {
        let state = AppState()
        state.statsRegions = []
        try check(!state.searchOwnsCommandF, "without the search region there is no modal to open")
        state.statsRegions = StatsPagesSwitch.built
        for screen: AppState.Screen in [.overview, .cpu, .memory, .agents, .network, .smartClean] {
            state.screen = screen
            try check(state.searchOwnsCommandF, "⌘F opens search from \(screen.rawValue)")
        }
        state.statsRegions = Set(StatsRegion.allCases).subtracting([.cpu])
        state.screen = .cpu
        try check(!state.searchOwnsCommandF, "a 0.5.1 CPU list keeps its own field and ⌘F")
        state.screen = .memory
        try check(state.searchOwnsCommandF, "RAM with its page on has no field of its own")
    }

    private static func aReleaseDrawsTheLogosAsDevelopmentDoes() throws {
        try check(StatsPagesSwitch.agentsSymbol == StatsPagesSwitch.nodesSymbol && AppState.Screen.agents.icon == StatsPagesSwitch.nodesSymbol,
                  "the Agents symbol is the Nodes shape in a release")
        try check(StatsPagesSwitch.replacesAgentGlyph, "a release draws a tool's logo, as a development build does")
        try check(StatsPagesSwitch.nodesSymbol != "terminal", "the symbol is never a command line's")
    }
}
