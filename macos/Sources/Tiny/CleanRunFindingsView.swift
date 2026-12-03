import AppKit
import SwiftUI

/// After a run, on Smart Clean's done view and the release Clean screen's result (FG3, RM2,
/// SL8, CV3): what moved to the Trash, apart from what was freed, with Empty Trash; then one line per cause the run left, its size in
/// the sentence and one neutral action. Never core's raw error text. Copy command turns into Scan again once the command is copied.
struct CleanRunFindings: View {
    let trashBytes: UInt64
    var requestedLine: String?
    let failures: [CleanFailureGroup]
    /// Nil hides Empty Trash (nothing went there, or the surface cannot run it).
    let emptyTrash: (() -> Void)?
    let perform: (CleanFailureGroup.Action) -> Void
    var alignment: HorizontalAlignment = .center

    /// Groups whose command was copied: their button now reads Scan again.
    @State private var copied: Set<CleanFailureGroup.Kind> = []

    var body: some View {
        VStack(alignment: alignment, spacing: Theme.Space.s2) {
            if trashBytes > 0 {
                line("\(CleanCopy.bytes(trashBytes)) moved to the Trash", button: emptyTrash.map { ("Empty Trash", $0) })
            }
            if let requestedLine { line(requestedLine, button: nil) }
            ForEach(failures) { group in
                let action: CleanFailureGroup.Action? = copied.contains(group.kind) ? .scanAgain : group.action
                line(group.sentence, button: action.map { action in
                    (action.title, {
                        if case .copyCommand = action { copied.insert(group.kind) } else { copied.remove(group.kind) }
                        perform(action)
                    })
                })
            }
        }
    }

    private func line(_ text: String, button: (title: String, run: () -> Void)?) -> some View {
        HStack(spacing: Theme.Space.s3) {
            Text(text).font(.scaled(.body)).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
            if let button {
                Button(button.title, action: button.run).buttonStyle(SmartCleanButtonStyle(kind: .soft)).focusEffectDisabled().fixedSize()
            }
        }
    }
}

/// Runs a cause's action. Scan again is the surface's own (Smart Clean scans its categories, the release screen everything).
@MainActor struct CleanFailureActionRunner {
    let permissions: PermissionsState?
    let scanAgain: @MainActor () -> Void

    func callAsFunction(_ action: CleanFailureGroup.Action) {
        switch action {
        case .allowAccess:
            permissions?.showGuide(.fullDiskAccess)
        case .automationSettings: permissions?.openSystemSettings(.finderAutomation)
        case .scanAgain: scanAgain()
        case .copyCommand(let command): SmartCleanManual.copy(command, to: .general)
        case .reveal(let path): NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        }
    }
}
