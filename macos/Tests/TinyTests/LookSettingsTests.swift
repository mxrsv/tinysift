import Foundation

/// Settings as a toolbar of panes: ← → move between the listed panes and hold at the ends.
enum LookSettingsTests {
    static func run() throws {
        try arrowsMoveAcrossTheListedPanes()
        try theBarDoesNotWrapAndSkipsNothing()
        print("PASS: 2 look v2 Settings checks (← → across panes, ends hold)")
    }

    private static func arrowsMoveAcrossTheListedPanes() throws {
        let all = SettingsSection.listed(hasAlerts: true)
        try check(all.count == 9, "a build with alerts lists nine panes")
        try check(SettingsSection.neighbour(of: .general, in: all, forward: true) == .menuBar, "→ from General is Menu Bar")
        try check(SettingsSection.neighbour(of: .permissions, in: all, forward: true) == .updates, "→ from Permissions is Updates")
        try check(SettingsSection.neighbour(of: .updates, in: all, forward: false) == .permissions, "← from Updates is Permissions")
        let noAlerts = SettingsSection.listed(hasAlerts: false)
        try check(SettingsSection.neighbour(of: .monitor, in: noAlerts, forward: true) == .agents, "→ skips Alerts when omitted")
    }

    private static func theBarDoesNotWrapAndSkipsNothing() throws {
        let all = SettingsSection.listed(hasAlerts: true)
        try check(SettingsSection.neighbour(of: all.first, in: all, forward: false) == nil, "← on the first pane does nothing")
        try check(SettingsSection.neighbour(of: all.last, in: all, forward: true) == nil, "→ on the last pane does nothing")
        var walked = [all[0]]
        while let next = SettingsSection.neighbour(of: walked.last, in: all, forward: true) { walked.append(next) }
        try check(walked == all, "→ from the first pane visits every listed pane once, in order")
    }
}
