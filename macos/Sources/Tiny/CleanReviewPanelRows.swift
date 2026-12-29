import SwiftUI

// What the Review list's rows share: the words for a tick, the name of the keep action, and the environment its sheets read.

enum CleanReviewTick {
    static func spoken(_ mark: ListCheck) -> String {
        switch mark {
        case .on: "ticked"
        case .mixed: "partly ticked"
        case .off: "not ticked"
        }
    }
}

enum CleanReviewRowView {
    static let keepTitle = "Always keep…"
}

private struct PreviewedRowKey: EnvironmentKey { static let defaultValue: String? = nil }

extension EnvironmentValues {
    /// Scenes only: the id of a row drawn as hovered, so a render shows its icon buttons.
    var cleanReviewPreviewedRow: String? {
        get { self[PreviewedRowKey.self] }
        set { self[PreviewedRowKey.self] = newValue }
    }
}

private struct OpenKeepPathKey: EnvironmentKey { static let defaultValue: (@MainActor (String) -> Void)? = nil }

extension EnvironmentValues {
    /// Set by the page that hosts `.protectionPanels`; nil where nothing does.
    var openKeepPath: (@MainActor (String) -> Void)? {
        get { self[OpenKeepPathKey.self] }
        set { self[OpenKeepPathKey.self] = newValue }
    }
}

private struct KeepDialogClosuresKey: EnvironmentKey { static let defaultValue = 0 }

extension EnvironmentValues {
    /// How often the `Always keep this path?` dialog over the page has closed; the Review panel takes keyboard focus back on each change
    /// (the dialog's own focus target, `ProtectionFocus.keep`, is bound by no row of this page).
    var keepDialogClosures: Int {
        get { self[KeepDialogClosuresKey.self] }
        set { self[KeepDialogClosuresKey.self] = newValue }
    }
}
