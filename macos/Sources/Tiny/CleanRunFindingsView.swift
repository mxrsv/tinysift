import AppKit
import SwiftUI

/// Runs a cause's action. Scan Again is the surface's own (Smart Clean scans its categories, the release screen everything).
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
