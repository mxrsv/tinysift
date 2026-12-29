import Foundation
import TinyEngine

extension AppState {
    /// A limit alert is on, or the toasts are, so the limits are read whatever is on screen (UG-A4, AL6; menubar-toasts T3).
    var alertsReadLimits: Bool { alertsOn && (alertsToast || !settings.alertsNotifying.isDisjoint(with: [.limitLow, .limitRunOut])) }

    /// The heat alert is on, or the toasts are, so thermal state is observed whatever is on screen (UG-A5; menubar-toasts T3).
    var alertsWatchHeat: Bool { alertsOn && (alertsToast || settings.alertsNotifying.contains(.hot)) }

    /// Every alert drops a toast under the menu bar item, whatever its `Notify` (menubar-toasts T3).
    var alertsToast: Bool { MenuBarToastSwitch.isOn && settings.alertToasts }

    /// What the alert rules read on one tick of the record: its newest whole-machine reading and startup disk, thermal state, and the
    /// newest reading of each limit window of the tools that are on (AL8), with the run-out rule's forecast of each (UG-A3).
    func alertReadings(usage: FfiSystemUsage?, disk: FfiDiskCapacity?, at now: Date = Date()) -> AlertReadings {
        let limits = statsFacts.limits.history.alertLimits(tools: settings.agentToolsOn, at: now)
        return AlertReadings(cpu: usage.flatMap { $0.cpuWarmingUp ? nil : $0.cpuPercent.map(Double.init) },
                             memoryPressure: usage?.memoryPressure, memoryUsed: usage?.memoryUsedBytes, memoryTotal: usage?.memoryTotalBytes,
                             diskUsed: disk.flatMap(StorageState.usedBytes), diskTotal: disk?.totalBytes,
                             thermal: statsFacts.thermal.level, limits: limits)
    }

    /// A click on a toast or a notification with the toasts' switch on (menubar-toasts T2, T16): the board's sheet or popover, or the
    /// sidebar window's page. The menu bar popover is the caller's to open. The caller brings the window forward.
    func openAlertTarget(_ target: AlertTarget) {
        switch target {
        case .diskSheet:
            screen = .overview
            openDiskSheet()
        case .storage: screen = .storage
        case .reviewSheet:
            screen = .overview
            openReviewSheet(.top)
        case .smartCleanReview: openCleanReview()
        case .boardPopover(let kind): openBoardPopover(kind)
        case .page(let page): screen = page
        case .agentsLimits: openAgents(.limits)
        case .menuBarPopover: break
        }
    }

    /// The board's CPU or Memory popover under its tile, from outside the board (menubar-toasts scope): any sheet over the board
    /// closes, and the SYSTEM strip opens the popover when it sees the request.
    func openBoardPopover(_ kind: BoardPopoverKind) {
        screen = .overview
        showBoardPopover(kind)
    }

    /// The popover under its tile: any sheet closes, and so does what waited behind the disk sheet or a flight still to play (it would
    /// open late, over nothing).
    func showBoardPopover(_ kind: BoardPopoverKind) {
        boardAfterDisk = nil
        boardResultWaits = nil
        boardSheet = nil
        closeSearch()
        guidedGivesWay()
        boardPage = .monitor
        boardPopoverAsked = kind
    }

    /// A click on a notification: the window's page that AL1 names. The caller brings the window forward (UG-A7).
    func openAlertPage(_ page: AlertPage) {
        switch page {
        case .smartClean: openCleanReview()
        case .agents: openAgents(.limits)
        // On the board CPU and Memory are their popovers under their tiles, as the menu bar's tiles open them; the popover's Show all
        // processes opens the Processes sheet (D27, D99).
        case .cpu: openProcessAlert(.cpu)
        case .ram: openProcessAlert(.memory)
        }
    }

    /// A CPU or Memory alert: its popover under its tile on the board.
    private func openProcessAlert(_ kind: BoardPopoverKind) {
        openBoardPopover(kind)
    }
}
