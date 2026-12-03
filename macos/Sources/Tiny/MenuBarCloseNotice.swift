import SwiftUI

/// The one line that says where the app went, the first time the main window closes.
enum MenuBarCloseNotice {
    static let text = "TinySift keeps running here"
    static let shownKey = "menuBarCloseNoticeShown"
    /// Long enough to read the line, short enough that nothing is left to dismiss.
    static let duration: Duration = .seconds(5)

    /// True once per app identity (the defaults domain is the bundle identifier), never again after that.
    static func claim(_ defaults: UserDefaults) -> Bool {
        guard !defaults.bool(forKey: shownKey) else { return false }
        defaults.set(true, forKey: shownKey)
        return true
    }
}

struct MenuBarCloseNoticeView: View {
    var body: some View {
        Text(MenuBarCloseNotice.text).font(.scaled(.body)).foregroundStyle(Theme.text)
            .fixedSize().padding(.horizontal, Theme.Space.s3).padding(.vertical, Theme.Space.s2)
    }
}
