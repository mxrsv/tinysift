import AppKit
import CoreServices

/// How TinySift was opened, read from the opening Apple event (GN1). Only the positive login-item marker counts as a login;
/// everything else is a launch by hand and shows the window as before.
enum LaunchOrigin: Equatable {
    /// `kAEOpenApplication` marked `keyAELaunchedAsLogInItem`.
    case login
    /// An open-application event without that marker: Finder, Spotlight, the Dock, `open -a`.
    case user
    /// No event, or one that is not an open-application event.
    case other

    init(event: NSAppleEventDescriptor?) {
        guard let event, event.eventClass == kCoreEventClass, event.eventID == kAEOpenApplication else {
            self = .other
            return
        }
        let marker = event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue
        self = marker == keyAELaunchedAsLogInItem ? .login : .user
    }
}

/// What `Open in the menu bar only at login` decides at launch, with no screen or window involved.
enum LaunchPresentation {
    /// The process starts without a Dock icon, so none flashes at a login launch. A launch by hand while this is true turns
    /// the policy back at once.
    static func startsAccessory(loginItemEnabled: Bool, menuBarOnlyAtLogin: Bool) -> Bool {
        loginItemEnabled && menuBarOnlyAtLogin
    }

    /// Hidden only at a login launch, with the setting on, while the app's own login item is enabled: the setting's row is enabled
    /// only then, so a login launch by another route (an item turned off, a leftover) never hides the window behind a switch the
    /// user cannot see take effect.
    static func showsWindow(origin: LaunchOrigin, menuBarOnlyAtLogin: Bool, loginItemEnabled: Bool) -> Bool {
        !(origin == .login && menuBarOnlyAtLogin && loginItemEnabled)
    }
}
