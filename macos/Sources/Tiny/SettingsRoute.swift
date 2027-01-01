import SwiftUI

/// A Settings section that something outside the window asked for, held until the Settings view takes it. A notification
/// would be lost when Settings is not open yet, because the view subscribes only once it exists.
@MainActor final class SettingsRoute: ObservableObject {
    static let shared = SettingsRoute()
    @Published var section: SettingsSection?
    /// The title of a row in that section to mark and scroll to, set before `section` and taken with it (D369).
    var row: String?
    /// The section Settings was left on, for the main window's tab: going to the board and back keeps the place (D282).
    var last = SettingsSection.initial
}
