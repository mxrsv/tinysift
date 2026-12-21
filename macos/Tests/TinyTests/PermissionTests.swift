import AppKit
import Foundation

/// The permission guides' state and checks, against a throwaway defaults suite, fake probes and a fake opener.
/// Nothing here reads a protected folder, asks macOS about Finder or opens System Settings.
@MainActor enum PermissionTests {
    static func run() async throws {
        try theLaunchAsksAtTheFirstScan()
        try await guideDismissalDoesNotHandleTheIntro()
        try fullDiskProbeReportsOnlyWhatItRead()
        try safariProbeReadsOnlySafarisContainer()
        try finderProbeMapsEveryStatus()
        try await refreshIsExplicitAndIndependent()
        try await openingSettingsProvesNothing()
        try accessDenialIsRecognisedNarrowly()
        try copyDoesNotOverclaim()
        try settingsHostsTheSharedGuide()
        try theAppIconDragsAsFinderDoes()
        try await guideReturnFlowKeepsPendingScanAndClearsOnDismiss()
        print(
            "PASS: 12 permission checks (the app icon drags as Finder does, the launch asks at the first scan, guide dismissal, Full Disk Access probe, Safari data probe, Finder statuses, explicit refresh, opening settings, denial matching, honest copy, Settings guide ownership, guide return flow)"
        )
    }

    /// T6 (owner's real-window walk, 2026-12-21): the guide's app icon writes what a drag from Finder writes, the file names among them,
    /// and a drop can only copy or link it, never move or delete the app.
    private static func theAppIconDragsAsFinderDoes() throws {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("tinysift-test-drag-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        let types = AppIconDrag.writer(for: URL(fileURLWithPath: "/Applications/TinySift.app")).writableTypes(for: pasteboard)
        try check(types.contains(.fileURL) && types.contains(NSPasteboard.PasteboardType("NSFilenamesPboardType")),
                  "the icon writes the file URL and the file names: \(types.map(\.rawValue))")
        try check(AppIconDrag.operations.contains(.copy) && !AppIconDrag.operations.contains(.move)
                  && !AppIconDrag.operations.contains(.delete), "a drop copies or links, never moves or deletes")
    }

    private static func settingsHostsTheSharedGuide() throws {
        let log = Log()
        let permissions = state(suite(), log: log)
        permissions.showGuide(.finderAutomation)
        try check(permissions.sheet(in: .main) == .guide(.finderAutomation), "existing warning guides belong to the main window")
        permissions.showGuide(.fullDiskAccess, host: .settings)
        try check(permissions.sheet(in: .main) == nil && permissions.sheet(in: .settings) == .guide(.fullDiskAccess),
                  "Settings owns its guide without depending on the main window")
        permissions.dismiss(in: .main)
        try check(permissions.sheet(in: .settings) != nil, "the old window's dismissal cannot close the Settings guide")
        permissions.dismiss(in: .settings)
        try check(permissions.sheet == nil, "closing the guide ends it")
        try check(log.count(.fullDiskAccess) == 0 && log.count(.finderAutomation) == 0 && !permissions.introHandled,
                  "guide routing itself neither probes nor changes an existing preference")
    }

    private final class Log: @unchecked Sendable {
        private let lock = NSLock()
        private var counts: [PermissionKind: Int] = [:]
        func hit(_ kind: PermissionKind) { lock.lock(); counts[kind, default: 0] += 1; lock.unlock() }
        func count(_ kind: PermissionKind) -> Int { lock.lock(); defer { lock.unlock() }; return counts[kind, default: 0] }
    }

    private static func probes(_ log: Log, fullDisk: PermissionObservation = .blocked("blocked"),
                               finder: PermissionObservation = .observed("allowed")) -> PermissionProbes {
        PermissionProbes(fullDiskAccess: { log.hit(.fullDiskAccess); return fullDisk },
                         finderAutomation: { log.hit(.finderAutomation); return finder })
    }

    /// Flipped mid-check to make the fake opener refuse.
    private final class Refusal: @unchecked Sendable { var on = false }

    private static func suite() -> UserDefaults {
        let defaults = UserDefaults(suiteName: "tinysift-permission-check-" + UUID().uuidString)!
        return defaults
    }

    private static func state(_ defaults: UserDefaults, log: Log = Log(), opens: @escaping @MainActor (URL) -> Bool = { _ in true })
        -> PermissionsState {
        PermissionsState(defaults: defaults, probes: probes(log), open: opens)
    }

    /// Widget board D33: the board has no welcome step. The launch reads Full Disk Access once and counts the introduction as handled,
    /// so the first scan asks (R7); with access observed nothing asks at all.
    private static func theLaunchAsksAtTheFirstScan() throws {
        let defaults = suite()
        let log = Log()
        let first = state(defaults, log: log)
        try check(!first.introHandled && first.sheet == nil, "a new state shows nothing until the launch asks")
        first.beginLaunch()
        try check(
            first.sheet == nil && log.count(.fullDiskAccess) == 1 && log.count(.finderAutomation) == 0,
            "the launch reads Full Disk Access once, Finder never, and shows no sheet")
        try check(first.introHandled && first.asksBeforeScan, "the introduction counts as handled, so the first scan asks")
        let relaunch = state(defaults)
        relaunch.beginLaunch()
        try check(relaunch.asksBeforeScan, "a relaunch still asks until the question is answered")
        relaunch.scanWithoutAccess()
        try check(!relaunch.asksBeforeScan, "Scan Without It ends the question")
        let other = state(suite())
        try check(!other.introHandled, "another app identity keeps its own flag")
        let granted = PermissionsState(defaults: suite(), probes: probes(log, fullDisk: .observed("read")), open: { _ in true })
        granted.beginLaunch()
        try check(granted.introHandled && !granted.asksBeforeScan, "access observed at launch asks nothing")
    }

    private static func guideDismissalDoesNotHandleTheIntro() async throws {
        let defaults = suite()
        let permissions = state(defaults)
        permissions.showGuide(.finderAutomation)
        try check(permissions.sheet == .guide(.finderAutomation), "a warning opens the guide")
        permissions.dismiss()
        try check(permissions.sheet == nil, "dismissing a guide runs nothing")
        try check(!permissions.introHandled, "a guide opened from a warning does not count as the introduction")
    }

    private static func fullDiskProbeReportsOnlyWhatItRead() throws {
        var asked: [String] = []
        let readable = PermissionProbes.fullDiskAccess(home: "/h") { asked.append($0); return 0 }
        guard case .observed(let scope) = readable else { throw PermissionCheckFailure("a readable folder is observed") }
        try check(asked == ["/h/Library/Safari"], "the first protected folder decides")
        try check(scope.contains("one location") && scope.contains("does not show"), "an observation names its scope and limit")
        let refused = PermissionProbes.fullDiskAccess(home: "/h") { _ in EPERM }
        guard case .blocked = refused else { throw PermissionCheckFailure("EPERM is blocked") }
        guard case .blocked = PermissionProbes.fullDiskAccess(home: "/h", read: { _ in EACCES }) else { throw PermissionCheckFailure("EACCES is blocked") }
        let second = PermissionProbes.fullDiskAccess(home: "/h") { $0.hasSuffix("Safari") ? ENOENT : 0 }
        guard case .observed = second else { throw PermissionCheckFailure("a missing first folder falls through to the next") }
        let none = PermissionProbes.fullDiskAccess(home: "/h") { _ in ENOENT }
        guard case .notVerified = none else { throw PermissionCheckFailure("no folder to test is not verified") }
        let odd = PermissionProbes.fullDiskAccess(home: "/h") { _ in EIO }
        guard case .notVerified = odd else { throw PermissionCheckFailure("an unrelated error is not a permission result") }
        var tried: [String] = []
        let container = "/h/Library/Containers/com.apple.Safari/Data/Library"
        let last = PermissionProbes.fullDiskAccess(home: "/h") { tried.append($0); return $0 == container ? EPERM : ENOENT }
        guard case .blocked(let shown) = last else { throw PermissionCheckFailure("Safari's container answers when the other two are missing") }
        try check(tried == ["/h/Library/Safari", "/h/Library/Mail", container] && shown.contains("~/Library/Containers/com.apple.Safari"),
                  "Safari's container is tried last and named")
    }

    private static func safariProbeReadsOnlySafarisContainer() throws {
        let container = "/h/Library/Containers/com.apple.Safari/Data/Library"
        var asked: [String] = []
        let readable = PermissionProbes.safariData(home: "/h") { asked.append($0); return 0 }
        guard case .observed = readable else { throw PermissionCheckFailure("a readable Safari container is observed") }
        try check(asked == [container], "the Safari probe reads Safari's container and nothing else")
        guard case .blocked = PermissionProbes.safariData(home: "/h", read: { _ in EPERM }) else { throw PermissionCheckFailure("EPERM on Safari's container is blocked") }
        guard case .blocked = PermissionProbes.safariData(home: "/h", read: { _ in EACCES }) else { throw PermissionCheckFailure("EACCES on Safari's container is blocked") }
        let mailOnly = PermissionProbes.safariData(home: "/h") { $0 == container ? EPERM : 0 }
        guard case .blocked = mailOnly else { throw PermissionCheckFailure("a readable Mail folder does not make Safari's data readable") }
        guard case .notVerified = PermissionProbes.safariData(home: "/h", read: { _ in ENOENT }) else { throw PermissionCheckFailure("a missing container is not verified") }
        guard case .notVerified = PermissionProbes.safariData(home: "/h", read: { _ in EIO }) else { throw PermissionCheckFailure("an unrelated error is not a permission result") }
        let faked = PermissionProbes(fullDiskAccess: { .observed("disk") }, finderAutomation: { .observed("finder") },
                                     safariData: { .blocked("safari") })
        guard case .blocked = faked.safariData(), case .observed = faked.fullDiskAccess() else {
            throw PermissionCheckFailure("the Safari probe is injectable apart from Full Disk Access")
        }
    }

    private static func finderProbeMapsEveryStatus() throws {
        guard case .observed = PermissionProbes.finderAutomation(status: { noErr }) else { throw PermissionCheckFailure("noErr is observed") }
        guard case .blocked = PermissionProbes.finderAutomation(status: { -1743 }) else { throw PermissionCheckFailure("-1743 is blocked") }
        guard case .notVerified(let asked) = PermissionProbes.finderAutomation(status: { -1744 }) else { throw PermissionCheckFailure("-1744 is not verified") }
        try check(asked == PermissionCopy.finderNotAsked, "not yet asked says so")
        guard case .notVerified = PermissionProbes.finderAutomation(status: { -600 }) else { throw PermissionCheckFailure("-600 is not verified") }
        guard case .notVerified(let other) = PermissionProbes.finderAutomation(status: { -50 }) else { throw PermissionCheckFailure("other statuses are not verified") }
        try check(other.contains("-50"), "an unknown status is reported, not guessed")
    }

    private static func refreshIsExplicitAndIndependent() async throws {
        let log = Log()
        let permissions = PermissionsState(defaults: suite(),
                                           probes: probes(log, fullDisk: .notVerified("unknown"), finder: .blocked("off")), open: { _ in true })
        try check(log.count(.fullDiskAccess) == 0, "creating the state checks nothing")
        await permissions.refresh().value
        try check(permissions.observation(.fullDiskAccess) == .notVerified("unknown") && permissions.observation(.finderAutomation) == .blocked("off"),
                  "a refresh records both observations")
        permissions.noteAutomationDenied()
        await permissions.refresh([.finderAutomation]).value
        try check(log.count(.fullDiskAccess) == 1, "a Finder denial does not re-read Full Disk Access")
        try check(log.count(.finderAutomation) >= 2, "a Finder denial looks at Finder again")
    }

    private static func openingSettingsProvesNothing() async throws {
        let refuse = Refusal()
        let permissions = PermissionsState(defaults: suite(), probes: probes(Log()), open: { _ in !refuse.on })
        try check(permissions.openSystemSettings(.fullDiskAccess), "an accepted URL reports opened")
        try check(permissions.observation(.fullDiskAccess) == .checking && permissions.settingsOpenFailed == nil,
                  "opening settings never marks access granted")
        refuse.on = true
        try check(!permissions.openSystemSettings(.finderAutomation) && permissions.settingsOpenFailed == .finderAutomation,
                  "a refused URL is remembered so the guide shows the manual route")
        try check(PermissionKind.fullDiskAccess.settingsURL.absoluteString.hasSuffix("Privacy_AllFiles")
                  && PermissionKind.finderAutomation.settingsURL.absoluteString.hasSuffix("Privacy_Automation"), "each guide opens its own pane")
        try check(PermissionCopy.manualPath(.fullDiskAccess).contains("Full Disk Access")
                  && PermissionCopy.manualPath(.finderAutomation).hasSuffix("Finder"), "the manual route names the pane and the Finder row")
    }

    private static func accessDenialIsRecognisedNarrowly() throws {
        try check(PermissionCopy.deniesAccess("Scan failed. TinyEngine.FfiError.Io(detail: \"Operation not permitted (os error 1)\")"), "EPERM text")
        try check(PermissionCopy.deniesAccess("Io(detail: \"Permission denied (os error 13)\")"), "EACCES text")
        try check(!PermissionCopy.deniesAccess("Io(detail: \"No such file or directory (os error 2)\")"), "a missing folder is not a permission problem")
        try check(!PermissionCopy.deniesAccess(StorageState.busyMessage), "a busy engine is not a permission problem")
    }

    private static func copyDoesNotOverclaim() throws {
        let line = PermissionCopy.unreadableFolders(2)
        try check(line.contains("lower bounds") && line.contains("possible cause") && !line.contains("Full Disk Access"),
                  "a skipped-folder count is not proof of a missing permission")
        try check(PermissionCopy.unreadableFolders(1).hasPrefix("1 folder could"), "one folder is singular")
        try check(PermissionCopy.cleanUnreadable.contains("possible cause"), "Clean's warning is hedged too")
        for kind in PermissionKind.allCases {
            let text = (PermissionCopy.facts(kind) + PermissionCopy.steps(kind)).joined(separator: " ")
            try check(text.contains(PermissionCopy.appName), "\(kind.title) guide names the running app")
            try check(!text.contains("Terminal"), "\(kind.title) guide never points at Terminal")
        }
        try check(PermissionCopy.facts(.fullDiskAccess).contains { $0.contains("cannot promise every file") }, "Full Disk Access is not promised to reach everything")
        try check(PermissionCopy.steps(.fullDiskAccess).joined().contains("never starts a scan"), "granting access starts no scan")
        try check(PermissionCopy.steps(.finderAutomation).joined().contains("scan and review again"), "Finder recovery needs a fresh review")
    }

    /// B10 (G1): granting Full Disk Access while the guide is open keeps `pendingScan` so the guide's button can start the scan; dismissing
    /// with Not Now clears it so a later relaunch starts nothing, while an explicit relaunch preserves it; opening the guide from Settings
    /// never carries a scan.
    private static func guideReturnFlowKeepsPendingScanAndClearsOnDismiss() async throws {
        final class Toggle: @unchecked Sendable { var granted = false }
        let toggle = Toggle()
        let defaults = suite()
        let probes = PermissionProbes(
            fullDiskAccess: { toggle.granted ? .observed("read ~/Library/Safari") : .blocked("blocked") },
            finderAutomation: { .observed("allowed") }
        )
        let permissions = PermissionsState(defaults: defaults, probes: probes, open: { _ in true })
        permissions.beginLaunch()
        permissions.allowAccess(thenScan: .boardSmartClean)
        try check(permissions.sheet == .guide(.fullDiskAccess) && permissions.pendingScan == .boardSmartClean,
                  "allowAccess opens the guide and stores the pending scan")
        try check(permissions.openedSettingsFor == nil, "System Settings has not been opened yet")
        try check(permissions.openSystemSettings(.fullDiskAccess) && permissions.openedSettingsFor == .fullDiskAccess,
                  "opening System Settings marks the guide eligible for Quit & Reopen")

        // Live grant while the guide is open: pendingScan stays for the user's explicit click.
        toggle.granted = true
        await permissions.refresh([.fullDiskAccess]).value
        try check(permissions.pendingScan == .boardSmartClean && permissions.sheet == .guide(.fullDiskAccess),
                  "accessObserved while the guide is open keeps pendingScan")
        try check(permissions.consumePendingScanFromGuide() == .boardSmartClean, "clicking Start Scan consumes the pending scan")
        try check(permissions.sheet == nil && permissions.pendingScan == nil && permissions.openedSettingsFor == nil,
                  "consuming closes the guide and clears state")
        try check(permissions.takePendingScan() == nil, "a later relaunch starts nothing once consumed")

        // Not Now drops the pending scan so a later relaunch cannot start a dismissed scan.
        toggle.granted = false
        let dismissedDefaults = suite()
        let dismissed = PermissionsState(defaults: dismissedDefaults, probes: probes, open: { _ in true })
        dismissed.beginLaunch()
        dismissed.allowAccess(thenScan: .largeFilesHome)
        dismissed.dismiss()
        try check(dismissed.pendingScan == nil && dismissed.openedSettingsFor == nil, "Not Now clears pendingScan")
        toggle.granted = true
        let nextLaunch = PermissionsState(defaults: dismissedDefaults, probes: probes, open: { _ in true })
        nextLaunch.beginLaunch()
        try check(nextLaunch.takePendingScan() == nil, "a dismissed guide never triggers a scan on a later launch")

        // Explicit Quit & Reopen keeps pendingScan across sheet teardown so the relaunched copy picks it up.
        toggle.granted = false
        let relaunchDefaults = suite()
        let relaunching = PermissionsState(defaults: relaunchDefaults, probes: probes, open: { _ in true })
        relaunching.beginLaunch()
        relaunching.allowAccess(thenScan: .boardSmartClean)
        relaunching.noteRelaunching(true)
        relaunching.dismiss()
        toggle.granted = true
        let reopened = PermissionsState(defaults: relaunchDefaults, probes: probes, open: { _ in true })
        reopened.beginLaunch()
        try check(reopened.takePendingScan() == .boardSmartClean, "relaunching preserves pendingScan for the new copy")

        // Opening the guide from Settings never offers or consumes a scan.
        reopened.showGuide(.fullDiskAccess, host: .settings)
        try check(reopened.pendingScan == nil && reopened.consumePendingScanFromGuide() == nil,
                  "Settings guide carries no pending scan")
    }
}

private struct PermissionCheckFailure: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}
