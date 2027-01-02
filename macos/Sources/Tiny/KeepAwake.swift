import Foundation
import Observation

// Keeps the Mac awake while the person's own scan runs, or while anything TinySift does changes files. A Mac left alone in the middle
// of one would fall asleep and finish it hours later, and App Nap slows an app with no window on screen. Only the sleep of an idle
// Mac waits: the display still turns off, and closing the lid or choosing Sleep still puts the Mac to sleep.
//
// Public API
//   AppState.holdsMacAwake   whether work the Mac must stay awake for is running
//   KeepAwake.start()        follows it from launch on, holding one system activity for as long as it is true

extension AppState {
    /// A change to the Mac (a clean, a move, an Undo, an uninstall, an update, whoever started it), or a scan the person asked for. Not a
    /// scan TinySift starts by itself (the schedule's, a low disk's, the daily measurement), nor the app and Homebrew lists it reads at launch.
    var holdsMacAwake: Bool {
        // Scan Everything takes over a scan it finds running, and that press is the person's.
        if actions.isRunning || everything.phase == .running { return true }
        // Projects reads git once its folders are found, which holds no scan slot and can take as long; a scan pressed while another runs waits for it.
        if projects.isScanning || clean.phase == .scanning && !clean.queuedScanIDs.isEmpty { return true }
        return runningScans.contains { scan in
            switch scan {
            case .appList, .caskList: false
            case .clean: clean.phase == .scanning && clean.scanIsAsked || smartCleanFolderScanning
            case .storage: storage.holdsSlot || breakdown.holdsSlot && breakdown.asked
            case .projects, .largeFiles, .browsers, .duplicates, .docker, .leftovers: true
            }
        }
    }
}

@MainActor final class KeepAwake {
    private let isWanted: @MainActor () -> Bool
    private let begin: @MainActor () -> any NSObjectProtocol
    private let end: @MainActor (any NSObjectProtocol) -> Void
    private var activity: (any NSObjectProtocol)?

    /// `begin` and `end` are the system's; checks count theirs.
    init(isWanted: @escaping @MainActor () -> Bool,
         begin: @escaping @MainActor () -> any NSObjectProtocol = {
             ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Scanning or cleaning")
         },
         end: @escaping @MainActor (any NSObjectProtocol) -> Void = { ProcessInfo.processInfo.endActivity($0) }) {
        self.isWanted = isWanted
        self.begin = begin
        self.end = end
    }

    var isHolding: Bool { activity != nil }

    func start() { follow() }

    private func follow() {
        let wanted = withObservationTracking { isWanted() } onChange: { [weak self] in
            // The change is not made yet when this is called: the next turn reads it.
            Task { @MainActor in self?.follow() }
        }
        if wanted, activity == nil {
            activity = begin()
        } else if !wanted, let held = activity {
            activity = nil
            end(held)
        }
    }
}
