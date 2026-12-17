import Foundation

/// The stats pages' switch: every build turns every region on, a screen routes to its new page only while its own region
/// is on, and the Agents symbol is never a command line's.
@MainActor enum StatsPagesSwitchTests {
    static func run() throws {
        try everyBuildTurnsEveryRegionOn()
        try aReleaseDrawsTheLogosAsDevelopmentDoes()
        print("PASS: 2 stats pages switch checks (every region on in a release, routing per region, ⌘F owner, release glyph)")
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

    private static func aReleaseDrawsTheLogosAsDevelopmentDoes() throws {
        try check(StatsPagesSwitch.agentsSymbol == StatsPagesSwitch.nodesSymbol && AppState.Screen.agents.icon == StatsPagesSwitch.nodesSymbol,
                  "the Agents symbol is the Nodes shape in a release")
        try check(StatsPagesSwitch.nodesSymbol != "terminal", "the symbol is never a command line's")
    }
}
