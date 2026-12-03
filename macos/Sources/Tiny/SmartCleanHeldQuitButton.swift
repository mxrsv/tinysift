import SwiftUI

/// What the held line's Quit needs from the app: the running app groups now, and the confirmation (`ActionState`). Set by the screen that
/// wires Smart Clean to the app; a page drawn without it shows the line without a Quit.
struct SmartCleanHeldQuit {
    let groups: @MainActor () -> [AppGroup]
    let actions: ActionState
}

private struct SmartCleanHeldQuitKey: EnvironmentKey { static let defaultValue: SmartCleanHeldQuit? = nil }

extension EnvironmentValues {
    var smartCleanHeldQuit: SmartCleanHeldQuit? {
        get { self[SmartCleanHeldQuitKey.self] }
        set { self[SmartCleanHeldQuitKey.self] = newValue }
    }
}

/// UR-M3: `Quit`, in the pill face, before `Scan Again` on the held line, drawn only when every app the line names is a running app bundle
/// (`SmartCleanHeldQuitRules.groups`); a command-line tool on the line leaves the sentence and `Scan Again` alone. It names no app on its
/// face (the sentence beside it does) and says `Quit <apps>` in its tooltip and to VoiceOver. It asks through the shared control, one confirmation per app, and scans again when
/// they are all gone. Off with Scan Again's reason while a scan or an action runs, and while its own quit is under way.
struct SmartCleanHeldQuitButton: View {
    /// Core's process names for the apps the line names (`SmartCleanCards.Layout.skipped`), and what the line calls them.
    let processes: [String]
    let names: [String]
    var blockedReason: String?
    let rescan: () -> Void
    @Environment(\.smartCleanHeldQuit) private var held
    @State private var working = false

    var body: some View {
        if let held, SmartCleanHeldQuitRules.groups(named: processes, in: held.groups()) != nil {
            let list = SmartCleanCards.list(names), spoken = AppQuitLabel.spoken(for: list)
            LookButton(title: AppQuitLabel.title(for: list, namesApp: true), action: { start(held) })
                .fixedSize().disabled(blockedReason != nil || working).help(blockedReason ?? spoken).accessibilityLabel(spoken)
        }
    }

    private func start(_ held: SmartCleanHeldQuit) {
        guard !working else { return }
        working = true
        Task {
            await SmartCleanHeldQuitRules.run(processes: processes, running: held.groups(),
                                              quit: { await AppQuitControl.quit($0, actions: held.actions) }, rescan: rescan)
            working = false
        }
    }
}
