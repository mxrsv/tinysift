import Foundation

/// The sidebar's sections, order and wording (NV2-NV3; CLEAN as amended by
/// SL1). Pure, so the checks can test them; `SidebarSections.swift` draws them.
/// The three card screens stay compiled but unlisted (CV1). Network and Battery are unlisted in every build since 2026-11-28
/// (HN1, HN4): their pages stay compiled, and bringing one back is a line here.
enum NavigationSections {
    static let monitorTitle = "MONITOR"
    static let cleanTitle = "CLEAN"

    struct Section: Equatable {
        let title: String
        let screens: [AppState.Screen]
    }

    static var sections: [Section] { sections(developmentPages: LoginItemsSwitch.built) }

    /// The sections with or without the pages a development build lists before the maintainer turns them on for release
    /// (`developmentPages`): Duplicates, after Large Files (spec 2026-12-04-duplicates-page, D1), and Login Items, last in CLEAN after
    /// Storage (spec 2026-12-04-login-items-page, D7, AC8). Projects is listed by its own switch (`ProjectsPageSwitch`), after
    /// Duplicates (spec 2026-12-04-projects-page).
    static func sections(developmentPages: Bool) -> [Section] {
        let duplicates: [AppState.Screen] = developmentPages ? [.duplicates] : []
        let loginItems: [AppState.Screen] = developmentPages ? [.loginItems] : []
        return [
            Section(title: monitorTitle, screens: [.overview, .cpu, .memory, .agents]),
            Section(title: cleanTitle, screens: [.smartClean, .largeFiles] + duplicates + (ProjectsPageSwitch.isOn ? [.projects] : [])
                    + [.browsers, .storage] + loginItems)
        ]
    }

    /// The pages only a development build lists. A scene of one draws a page the development app reaches (`SceneSurface`).
    static let developmentOnly: [AppState.Screen] = [.duplicates, .loginItems]

    /// What the sidebar lists, in order: the Monitor/Clean sections every build has since the owner approved them (2026-11-08).
    static var listed: [AppState.Screen] { sections.flatMap(\.screens) }

    /// The old Applications and Storage Explorer settings both need to be hidden to hide the combined page.
    static func effectiveHidden(_ hidden: Set<AppState.Screen>) -> Set<AppState.Screen> {
        let both = hidden.contains(.storage) && hidden.contains(.apps)
        return hidden.subtracting([.storage, .apps]).union(both ? [.storage] : [])
    }

    /// The Storage switch writes both old settings so the upgrade rule also works after a relaunch.
    static func hidden(_ hidden: Set<AppState.Screen>, setting screen: AppState.Screen, listed: Bool) -> Set<AppState.Screen> {
        let screens: Set<AppState.Screen> = screen == .storage ? [.storage, .apps] : [screen]
        return listed ? hidden.subtracting(screens) : hidden.union(screens)
    }

    /// The pages `Sidebar pages` has a switch for (MO3), in sidebar order: every listed page but Overview and Smart Clean, and Battery
    /// only on a Mac that has one, should it be listed again (it is not since HN1).
    @MainActor static func switchable(hasBattery: Bool) -> [AppState.Screen] {
        listed.filter {
            !AppSettings.neverHiddenScreens.contains($0) && ($0 != .battery || hasBattery)
        }
    }

    /// Whether this Mac has an internal battery, for the two Settings pages that list Battery and have no `AppState`. One power-source
    /// read, the first time a page asks; whether a Mac has a battery does not change while the app runs.
    static let macHasBattery = BatteryPage.isListed(BatteryReader.read())
}

extension AppState.Screen {
    /// What the Monitor/Clean sidebar and the screen's header call it (NV3); the others keep their name.
    var navigationTitle: String {
        switch self {
        case .apps: "Applications"
        case .storage: "Storage"
        default: rawValue
        }
    }

    /// What the sidebar, search and the popover call it.
    var title: String { navigationTitle }

    /// The page draws the shared page toolbar under the window buttons (`LookToolbar`); a page without one keeps clear of them.
    var drawsPageToolbar: Bool {
        switch self {
        case .overview, .agents, .cpu, .memory, .network, .storage, .apps, .smartClean, .largeFiles, .duplicates, .browsers, .projects, .loginItems: true
        case .battery, .clean, .cachesLogs, .developer, .filesTrash: false
        }
    }

    /// The catalogue's screen for a card screen; nil for every other.
    var cardScreen: CleanCatalog.Screen? {
        switch self {
        case .cachesLogs: .cachesLogs
        case .developer: .developer
        case .filesTrash: .filesTrash
        default: nil
        }
    }

    /// Clean, Storage, Apps and the card screens never show an inspector of the screen they came from.
    var hasOwnDetail: Bool {
        switch self {
        case .clean, .storage, .apps, .cachesLogs, .developer, .filesTrash, .smartClean, .largeFiles, .duplicates, .browsers, .projects, .loginItems: true
        case .overview, .agents, .cpu, .memory, .network, .battery: false
        }
    }
}
