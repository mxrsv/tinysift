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
            ForEach(DevFlag.allCases.filter { !DevFlags.trialOff.contains($0) }) { flag in
                Toggle(flag.menuTitle, isOn: Binding(get: { flags.chosen(flag) }, set: { flags.set(flag, $0); state.devFlagsChanged() }))
            }
        }
    }
}
#endif
