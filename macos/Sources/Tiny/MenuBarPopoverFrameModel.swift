import Foundation

/// The development switch for the new menu bar popover (§3.5, plan tasks 07–09, FU77): on in
/// development builds until the owner approves it by eye, so `main` stays releasable (W17). Off, the popover is today's rail, pages and
/// footer, and Settings keeps its Menu Bar page. The cut-over deletes the old frame, the Menu Bar page and this switch.
enum NewPopoverSwitch {
    /// On in every build since 2026-11-26: the owner turned every development switch on for release.
    static let built = true
}

/// The new popover's size (UG-PO1, FU59, FU63, FU70): 480 × 660 wherever it fits. On a screen whose visible frame is shorter the height
/// caps to it, less the room the popover's arrow and edge need; only the page's list gives up height. It never outgrows the screen: on a
/// frame too short for the page's fixed parts the list has no room left, and the popover still ends above the screen's edge.
enum PopoverFrameSize {
    static let width: CGFloat = 480
    static let height: CGFloat = 660
    /// What AppKit draws around the content, the arrow under the menu bar and the border: 26 pt tall. Measured 2026-11-30, when a
    /// 480 × 660 content counted it twice and made a 532 × 712 window.
    static let chromeHeight: CGFloat = 26
    /// The gap the popover's window keeps above the screen's bottom edge (the Dock).
    static let bottomGap: CGFloat = 8
    /// The visible height the content gives up, so the whole window, chrome included, ends `bottomGap` above the edge.
    static let screenMargin: CGFloat = chromeHeight + bottomGap

    /// The height on a screen whose visible frame (menu bar and Dock excluded) is `visible` tall; 660 when it is not known.
    static func height(visible: CGFloat?) -> CGFloat {
        guard let visible else { return height }
        return max(0, min(height, visible - screenMargin))
    }

    /// The popover's `contentSize` for a screen `visible` tall: the frame alone. AppKit adds its border and the arrow's room around it
    /// and hands them to the content as the safe area, where the frame's fill runs on (`hasFullSizeContent`). Set before every show,
    /// never from the content's own size: that size counts the safe area already, so the border came twice, and it reached the popover
    /// only once it was on screen, which left the content in the window's corner (2026-11-30: a 532 × 712 window, a 13 pt band above and
    /// to the right).
    static func popoverContentSize(visible: CGFloat?) -> CGSize {
        CGSize(width: width, height: height(visible: visible))
    }
}

extension PopoverPage {
    /// The tabs' one order (UG-PO2, FU54, FU67): no setting reorders or hides them. Network and Battery have no tab since 2026-11-28
    /// (HN2); their pages stay compiled.
    static let tabOrder: [PopoverPage] = [.cpu, .ram, .agents, .disk]

    /// The pages `Opens on` can name (PP3): this Mac's pages that the popover draws, so only the tabs in the new frame (HN2). A saved
    /// Network or Battery is not among them and reads as `Last page`, as a page that is off does.
    static func opensOnPages(hasBattery: Bool, tabbed: Bool = NewPopoverSwitch.built) -> [PopoverPage] {
        available(hasBattery: hasBattery).filter { !tabbed || tabOrder.contains($0) }
    }
}

/// An item of the Clean rail under the page (UG-PO9, FU52, FU58): it only opens its page in the window, never cleans (FU4, `[I 10]`).
enum PopoverCleanItem: CaseIterable, Sendable {
    case smartClean, largeFiles, applications, worktrees

    var title: String {
        switch self {
        case .smartClean: AppState.Screen.smartClean.rawValue
        case .largeFiles: AppState.Screen.largeFiles.rawValue
        case .applications: "Applications"
        case .worktrees: "Worktrees"
        }
    }

    /// The window sidebar's symbol for the page it opens; Worktrees, which has no sidebar row, takes the branch.
    var symbol: String {
        switch self {
        case .smartClean: AppState.Screen.smartClean.icon
        case .largeFiles: AppState.Screen.largeFiles.icon
        case .applications: AppState.Screen.apps.icon
        case .worktrees: "arrow.triangle.branch"
        }
    }

    /// The page's name where hovering says where the item goes: Worktrees live on Agents.
    var opens: String { self == .worktrees ? PopoverPage.agents.title : title }
}

/// A tab: its page and the dot in its corner (UG-PO3).
struct PopoverTab: Equatable, Sendable {
    let page: PopoverPage
    /// `nil` while the page has no reading yet, as today's rail (MV-22).
    let mark: PopoverRailMark?
}

/// A Clean rail item: whether news waits there (the news-blue dot, FU72) and what hovering says.
struct PopoverRailEntry: Equatable, Sendable {
    let item: PopoverCleanItem
    let news: Bool
    /// The figure, then where the click goes: `24 GB to clean · Opens Smart Clean`.
    let hint: String
}

/// The footer's `N alerts` (UG-PO10, FU69): the active warnings' count, the most severe one's colour, and the page it opens.
struct PopoverAlertCount: Equatable, Sendable {
    let count: Int
    let worst: Severity
    let target: PopoverPage

    var title: String { count == 1 ? "1 alert" : "\(count) alerts" }
}

/// Everything the new frame draws around the page: the tabs, the Clean rail and `N alerts`. The footer has no Quit TinySift: the status
/// item's right-click menu keeps it (FU65).
struct PopoverFrameModel: Equatable, Sendable {
    let tabs: [PopoverTab]
    let rail: [PopoverRailEntry]
    /// `nil` while no warning is active.
    let alerts: PopoverAlertCount?

    init(_ readings: PopoverReadings) {
        tabs = readings.tabs.map { PopoverTab(page: $0, mark: readings.tabMark($0)) }
        rail = PopoverCleanItem.allCases.map { readings.railEntry($0) }
        let warnings = readings.alerts()
        if let worst = warnings.worst, let target = warnings.target {
            alerts = PopoverAlertCount(count: warnings.count, worst: worst, target: target)
        } else {
            alerts = nil
        }
    }
}

extension PopoverReadings {
    /// The tabs in their fixed order; Battery, were it a tab again, only on a Mac whose battery is listed (UG-PO12).
    var tabs: [PopoverPage] { PopoverPage.tabOrder.filter { $0 != .battery || battery != nil } }

    /// The page the new frame draws: the chosen one while it has a tab, else the first tab that has something to show (CPU).
    func shownTab(_ chosen: PopoverPage?) -> PopoverPage {
        if let chosen, tabs.contains(chosen) { return chosen }
        return PopoverPage.start(among: tabs)
    }

    /// A tab's dot always reads the active warnings (UG-PO3), whatever `AlertCountSwitch` says; the disk scan stays as today.
    func tabMark(_ page: PopoverPage) -> PopoverRailMark? {
        var readings = self
        readings.alertCountOn = true
        return readings.railMark(page)
    }

    /// A rail item's dot and hover. News is what waits on the page: space a scan found, app updates, worktrees that can go; Large Files
    /// has none (UG-PO9).
    func railEntry(_ item: PopoverCleanItem) -> PopoverRailEntry {
        let figure: String? = switch item {
        case .smartClean: cleanTotal
        case .largeFiles: nil
        case .applications: appUpdates.flatMap { $0 > 0 ? ($0 == 1 ? "1 update" : "\($0) updates") : nil }
        case .worktrees: worktreesToGo > 0 ? Self.worktrees(worktreesToGo, bytes: worktreesToGoBytes) : nil
        }
        let opens = "Opens " + item.opens
        return PopoverRailEntry(item: item, news: figure != nil, hint: figure.map { "\($0) · \(opens)" } ?? opens)
    }

    private static func worktrees(_ count: Int, bytes: UInt64?) -> String {
        (count == 1 ? "1 worktree" : "\(count) worktrees") + (bytes.map { " · " + CleanCopy.bytes($0) } ?? "")
    }
}

extension AppState {
    /// A Clean rail item opens its page and starts nothing (UG-PO9, AC-PO6): Smart Clean without a scan, as the right-click menu does
    /// (RC4); Worktrees on Agents, where the worktrees card reads its list when the page opens.
    func openFromCleanRail(_ item: PopoverCleanItem) {
        switch item {
        case .smartClean: openCleanReview()
        case .largeFiles: openLargeFiles()
        case .applications: screen = .apps
        case .worktrees: openAgents(.limits)
        }
    }

    /// What waits behind the Clean rail, from what the app already holds: Homebrew's last outdated list where App updates is built, and
    /// the worktrees card's last listed model. Nothing here asks for a list.
    var cleanRailNews: (appUpdates: Int?, worktreesToGo: Int, worktreesBytes: UInt64?) {
        let model = worktrees.model
        let toGo = model.phase == .listed ? model.selectable : []
        let bytes = toGo.reduce(UInt64(0) as UInt64?) { total, row in total.flatMap { total in row.bytes.map { total + $0 } } }
        return (appUpdatesOn ? cask.updates.count : nil, toGo.count, toGo.isEmpty ? nil : bytes)
    }
}
