#if TINY_SNAPSHOTS || TINY_UNRELEASED
import AppKit
import SwiftUI

/// Development and canary builds only: the menu bar's Develop menu, which turns the unreleased features' switches (`DevFlags`) off
/// and on. A distribution build has no such menu.
struct DevelopMenu: View {
    let flags: DevFlags
    let state: AppState

    var body: some View {
        Section("Unreleased Features") {
            ForEach(DevFlag.allCases) { flag in
                Toggle(flag.menuTitle, isOn: Binding(get: { flags.chosen(flag) }, set: { flags.set(flag, $0); state.devFlagsChanged() }))
            }
        }
        if flags.waitsForRelaunch {
            Divider()
            Button("Relaunch to Apply", action: relaunch)
        }
    }

    /// Settings › Permissions' relaunch (`AppRelaunch`): refused while work runs, and this copy quits only once the new one started.
    private func relaunch() {
        let clean = state.clean
        Task { @MainActor in
            let outcome = await AppRelaunch.perform({
                AppRelaunch.Activity(actionRunning: clean.actions.isRunning, cleanBusy: clean.isBusy, writeElsewhere: clean.writeElsewhere(),
                                     scanElsewhere: clean.scanElsewhere())
            }, using: SystemAppRelauncher())
            let note: String? = switch outcome {
            case .blocked(let reason): reason
            case .couldNotStart: AppRelaunch.failedNote
            case .secondCopyOpen: AppRelaunch.secondCopyNote
            case .relaunching: nil
            }
            if let note { state.actions.post(ActionNotice(tone: .warning, text: note)) }
        }
    }
}
#endif
