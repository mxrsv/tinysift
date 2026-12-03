import AppKit
import CoreServices

/// GN1 and GN2: how a launch is read from its Apple event, what each origin
/// and the setting decide, and the dark appearance every window takes (DS91).
@MainActor enum LaunchPresentationTests {
    static func run() async throws {
        try originIsReadFromTheOpeningEvent()
        try theTruthTablesDecideTheWindowAndTheDockIcon()
        try everyWindowButTheMenuBarItemIsDark()
        print("PASS: 3 launch and appearance checks (origin from fake events, startsAccessory and showsWindow truth tables, every window but the menu bar item's is dark)")
    }

    private static func event(class eventClass: UInt32 = kCoreEventClass, id: UInt32 = kAEOpenApplication, marker: UInt32? = nil) -> NSAppleEventDescriptor {
        let descriptor = NSAppleEventDescriptor(
            eventClass: eventClass, eventID: id, targetDescriptor: nil,
            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        if let marker { descriptor.setParam(NSAppleEventDescriptor(enumCode: marker), forKeyword: keyAEPropData) }
        return descriptor
    }

    private static func originIsReadFromTheOpeningEvent() throws {
        try check(LaunchOrigin(event: event(marker: keyAELaunchedAsLogInItem)) == .login, "an open event marked as a login item is a login")
        try check(LaunchOrigin(event: event()) == .user, "an open event with no marker is a launch by hand")
        try check(LaunchOrigin(event: event(marker: keyAELaunchedAsServiceItem)) == .user, "another marker is a launch by hand")
        try check(LaunchOrigin(event: nil) == .other, "no event is not a login")
        try check(LaunchOrigin(event: event(id: kAEOpenDocuments, marker: keyAELaunchedAsLogInItem)) == .other,
                  "the marker on an event that is not an open-application event does not count")
        try check(LaunchOrigin(event: event(class: UInt32(kInternetEventClass), marker: keyAELaunchedAsLogInItem)) == .other,
                  "the marker on an event of another class does not count")
    }

    private static func theTruthTablesDecideTheWindowAndTheDockIcon() throws {
        for loginItem in [false, true] {
            for setting in [false, true] {
                try check(LaunchPresentation.startsAccessory(loginItemEnabled: loginItem, menuBarOnlyAtLogin: setting) == (loginItem && setting),
                          "starts without a Dock icon only with the login item and the setting on (item \(loginItem), setting \(setting))")
            }
        }
        for origin in [LaunchOrigin.login, .user, .other] {
            for setting in [false, true] {
                for loginItem in [false, true] {
                    let expected = !(origin == .login && setting && loginItem)
                    try check(LaunchPresentation.showsWindow(origin: origin, menuBarOnlyAtLogin: setting, loginItemEnabled: loginItem) == expected,
                              "the window is hidden only at a login launch with the setting on and the login item enabled (\(origin), setting \(setting), item \(loginItem))")
                }
            }
        }
    }

    /// DS91: the app is dark-only, and the menu bar item's window keeps following the menu bar.
    private static func everyWindowButTheMenuBarItemIsDark() throws {
        let appearance = WindowAppearance()
        _ = NSApplication.shared
        let window = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let skipped = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        skipped.isReleasedWhenClosed = false
        appearance.statusItemWindow = { skipped }
        var announced: [NSAppearance?] = []
        appearance.onChange = { announced.append($0) }
        appearance.apply(to: window)
        appearance.apply(to: skipped)
        try check(window.appearance?.name == .darkAqua, "a window draws dark")
        try check(skipped.appearance == nil, "the menu bar item's window never takes it")
        appearance.applyToAll()
        try check(announced.last??.name == .darkAqua, "the popovers are told dark")
        window.close()
        skipped.close()
    }
}
