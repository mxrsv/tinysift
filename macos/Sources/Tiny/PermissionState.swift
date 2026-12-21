import AppKit
import ApplicationServices
import Foundation
import Observation

/// Read-only checks of what macOS lets TinySift do. None can raise a system prompt:
/// Full Disk Access is judged from a plain directory read of a folder that only that permission guards, and
/// Finder Automation from `AEDeterminePermissionToAutomateTarget` with `askUserIfNeeded` false. The only container
/// opened is Safari's, which Full Disk Access guards. No check opens Desktop or Documents, reads the TCC database or
/// changes a file.
struct PermissionProbes: Sendable {
    var fullDiskAccess: @Sendable () -> PermissionObservation
    var finderAutomation: @Sendable () -> PermissionObservation
    /// Whether Safari's own data can be read, for the Browsers page's Safari part. Defaults to the real read so
    /// fixtures that fake only the two kinds above keep compiling; they never reach it.
    var safariData: @Sendable () -> PermissionObservation = { PermissionProbes.safariData() }

    static let system = PermissionProbes(
        fullDiskAccess: { fullDiskAccess() },
        finderAutomation: { finderAutomation() },
        safariData: { safariData() })

    func observe(_ kind: PermissionKind) -> PermissionObservation {
        switch kind {
        case .fullDiskAccess: fullDiskAccess()
        case .finderAutomation: finderAutomation()
        }
    }

    /// Safari's container library, made with the container on every Mac with Safari. Its cookies, caches and local
    /// storage sit below it.
    static let safariContainerFolder = "Library/Containers/com.apple.Safari/Data/Library"

    /// Folders under the home folder that macOS guards with Full Disk Access alone; a refused read is silent.
    /// The first one that exists decides; Safari's container is last, so it answers only when the other two are missing.
    static let protectedFolders = ["Library/Safari", "Library/Mail", safariContainerFolder]

    /// 0 when the folder could be opened, otherwise the `errno` of the refusal.
    static func readFolder(_ path: String) -> Int32 {
        guard let directory = opendir(path) else { return errno }
        closedir(directory)
        return 0
    }

    static func fullDiskAccess(home: String = NSHomeDirectory(), folders: [String] = protectedFolders,
                               read: (String) -> Int32 = readFolder) -> PermissionObservation {
        for folder in folders {
            let shown = "~/" + folder
            switch read(home + "/" + folder) {
            case 0: return .observed(PermissionCopy.fullDiskObserved(shown))
            case EPERM, EACCES: return .blocked(PermissionCopy.fullDiskBlocked(shown))
            default: continue
            }
        }
        return .notVerified(PermissionCopy.fullDiskUnknown)
    }

    /// The same read and `errno` reading as `fullDiskAccess`, on Safari's container only: a readable Mail folder
    /// says nothing about Safari's data.
    static func safariData(home: String = NSHomeDirectory(), read: (String) -> Int32 = readFolder) -> PermissionObservation {
        fullDiskAccess(home: home, folders: [safariContainerFolder], read: read)
    }

    static let finderBundleIdentifier = "com.apple.finder"
    private static let eventNotPermitted: OSStatus = -1743
    private static let wouldRequireConsent: OSStatus = -1744
    private static let processNotFound: OSStatus = -600

    /// Asks macOS what it would answer, without letting it ask the user.
    static func finderStatus() -> OSStatus {
        let target = NSAppleEventDescriptor(bundleIdentifier: finderBundleIdentifier)
        guard let descriptor = target.aeDesc else { return processNotFound }
        return AEDeterminePermissionToAutomateTarget(descriptor, typeWildCard, typeWildCard, false)
    }

    static func finderAutomation(status: () -> OSStatus = finderStatus) -> PermissionObservation {
        switch status() {
        case noErr: .observed(PermissionCopy.finderObserved)
        case eventNotPermitted: .blocked(PermissionCopy.finderBlocked)
        case wouldRequireConsent: .notVerified(PermissionCopy.finderNotAsked)
        case processNotFound: .notVerified(PermissionCopy.finderNotRunning)
        case let other: .notVerified(PermissionCopy.finderOther(other))
        }
    }
}

/// What the permission sheet shows: one guide. The identity is constant so moving from one guide to the other swaps the content
/// instead of dismissing and presenting another sheet.
enum PermissionSheet: Identifiable, Equatable {
    case guide(PermissionKind)

    var id: String { "permissions" }
}

/// The scan a person asked for with `Allow Full Disk Access` (R7), run once at the next launch if macOS quit and reopened TinySift
/// after access was granted (FX4).
enum PendingScan: String, CaseIterable, Sendable {
    /// Smart Clean's one scan of every category.
    case smartClean
    /// The same scan asked for from the board's Smart Clean tile (widget-board D32): the relaunch runs it on the board.
    case boardSmartClean
    /// Storage Explorer's `Scan Home Folder`.
    case storageHome
    /// Large Files' `Start Scan` over the home folder.
    case largeFilesHome

    /// The page it reopens on.
    var screen: AppState.Screen {
        switch self {
        case .smartClean: .smartClean
        case .boardSmartClean: .overview
        case .storageHome: .storage
        case .largeFilesHome: .largeFiles
        }
    }

    /// Where the guide's last step says the relaunch returns.
    var placeName: String { self == .boardSmartClean ? "the board" : screen.title }

    /// The guide's primary button once Full Disk Access is observed in the same session (B10 / G1).
    var startButtonTitle: String {
        switch self {
        case .smartClean, .boardSmartClean: "Start Scan"
        case .storageHome: "Scan Home Folder"
        case .largeFilesHome: "Scan Large Files"
        }
    }
}

/// Only one window presents the shared guide. Settings remains usable when the main window is closed.
enum PermissionSheetHost { case main, settings }

/// The introduction flag, the first scan's question, the open guide and the latest access observations.
/// The flags only record what the person chose; they never say anything about macOS authorization.
/// Observations are refreshed at launch, when a permission surface opens, when the app becomes active again (which covers the return
/// from System Settings) and when an operation reports a denial. There is no polling (spec PM1, PM5).
@MainActor @Observable
final class PermissionsState {
    /// One stable key per app identity (the defaults domain is the bundle identifier), never versioned. Set at launch, and by the
    /// introduction earlier versions showed, so an install that handled that is not asked again.
    static let introKey = "permissionIntroHandled"
    /// The first scan after a skipped step was answered (R7): `Scan Without It`, or `Set Up Permissions` on the step, which is no skip.
    static let scanAskKey = "permissionScanAskHandled"
    /// The scan `Allow Full Disk Access` asked for and when: `["scan": PendingScan.rawValue, "at": Date]`.
    static let pendingScanKey = "permissionPendingScan"
    /// How long a pending scan waits for the relaunch macOS offers (Quit & Reopen); a later launch starts nothing.
    static let pendingScanLifetime: TimeInterval = 30 * 60

    private(set) var sheet: PermissionSheet?
    private(set) var introDone: Bool
    private(set) var scanAskDone: Bool
    private(set) var sheetHost: PermissionSheetHost = .main
    private(set) var observations: [PermissionKind: PermissionObservation] = [:]
    /// The kind whose System Settings pane could not be opened, so its guide shows the manual route.
    private(set) var settingsOpenFailed: PermissionKind?
    /// The kind whose System Settings pane was opened from the guide in this session (B10 / G1): lets the guide offer Quit & Reopen.
    private(set) var openedSettingsFor: PermissionKind?
    /// True while an explicit Quit & Reopen is in flight, so sheet teardown does not clear the pending scan.
    private(set) var relaunching = false
    @ObservationIgnored private var generations: [PermissionKind: Int] = [:]
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let probes: PermissionProbes
    @ObservationIgnored private let open: @MainActor (URL) -> Bool

    /// Checks and fixtures pass their own defaults, probes and opener; the app uses the standard ones.
    init(defaults: UserDefaults = .standard, probes: PermissionProbes = .system,
         open: @escaping @MainActor (URL) -> Bool = { NSWorkspace.shared.open($0) }) {
        self.defaults = defaults
        self.probes = probes
        self.open = open
        introDone = defaults.bool(forKey: Self.introKey)
        scanAskDone = defaults.bool(forKey: Self.scanAskKey)
    }

    var introHandled: Bool { introDone }

    /// The Safari container read these probes make (R11): the Browsers page asks it on every scan.
    var safariData: @Sendable () -> PermissionObservation { probes.safariData }

    func observation(_ kind: PermissionKind) -> PermissionObservation { observations[kind] ?? .checking }

    // MARK: Launch (R6)

    /// Called once per interactive launch, before the window draws: reads Full Disk Access at once (one directory read, no prompt).
    /// Access already observed answers the first scan's question for this app identity (spec "Behavior and error cases"). The board has
    /// no welcome step (spec 2026-12-13-widget-board, D33): Full Disk Access is asked by the first scan (R7) and from Settings ›
    /// Permissions only. Snapshot, smoke and other noninteractive runs never call it.
    func beginLaunch() {
        observe(.fullDiskAccess, probes.fullDiskAccess())
        if case .observed = observation(.fullDiskAccess) {
            markIntroHandled()
            markScanAskHandled()
            return
        }
        if !introDone { markIntroHandled() }
    }

    // MARK: The first scan after a skip (R7)

    /// A scan control draws `Scan Without It` and `Allow Full Disk Access` in its place: the step was skipped (or handled by an earlier
    /// version's introduction), the question was not answered, and the probe reads Blocked or Not verified. Nothing shows before the
    /// probe answers (evidence before blame).
    var asksBeforeScan: Bool {
        guard introDone, !scanAskDone else { return false }
        switch observation(.fullDiskAccess) {
        case .blocked, .notVerified: return true
        case .observed, .checking: return false
        }
    }

    /// `Scan Without It`: remembered, so after it only the pages' own warnings remain (R1–R3). The caller then scans; a scan kept for the
    /// relaunch is dropped, since this one runs now.
    func scanWithoutAccess() {
        markScanAskHandled()
        forgetPendingScan()
    }

    /// `Allow Full Disk Access`: the guide, and the scan to run if macOS quits and reopens TinySift once access is granted.
    func allowAccess(thenScan scan: PendingScan, now: Date = Date()) {
        showGuide(.fullDiskAccess)
        defaults.set(["scan": scan.rawValue, "at": now], forKey: Self.pendingScanKey)
        pendingScan = scan
    }

    /// The scan the guide's last step promises (FX4); nil when the guide was opened another way.
    private(set) var pendingScan: PendingScan?

    /// The kept scan no longer stands: the person scanned without access, opened the guide another way, or access took effect in this
    /// session (PM2: granting never rescans). Only the relaunch macOS offers right after `Allow Full Disk Access` runs it.
    private func forgetPendingScan() {
        defaults.removeObject(forKey: Self.pendingScanKey)
        pendingScan = nil
    }

    /// At launch, after `beginLaunch`: the pending scan when access is observed and the intent is recent, then forgotten either way, so it
    /// runs at most once and a quit days later starts nothing.
    func takePendingScan(now: Date = Date()) -> PendingScan? {
        defer {
            defaults.removeObject(forKey: Self.pendingScanKey)
            pendingScan = nil
        }
        guard let stored = defaults.dictionary(forKey: Self.pendingScanKey), let raw = stored["scan"] as? String,
              let scan = PendingScan(rawValue: raw), let at = stored["at"] as? Date,
              (0...Self.pendingScanLifetime).contains(now.timeIntervalSince(at)) else { return nil }
        guard case .observed = observation(.fullDiskAccess) else { return nil }
        return scan
    }

    /// Consumes the pending scan when the user clicks the guide's post-grant scan button (B10 / G1): closes the guide, clears the stored
    /// intent so a later launch never re-runs it, and returns the scan to run. Returns nil unless Full Disk Access is observed and a scan
    /// was waiting.
    func consumePendingScanFromGuide() -> PendingScan? {
        guard case .observed = observation(.fullDiskAccess), let scan = pendingScan else { return nil }
        forgetPendingScan()
        sheet = nil
        settingsOpenFailed = nil
        openedSettingsFor = nil
        return scan
    }

    /// Marks an explicit relaunch in flight so dismissing the sheet on termination preserves `pendingScan` for the new copy.
    func noteRelaunching(_ active: Bool) { relaunching = active }

    /// Opens the reusable guide. Granting access never rescans: the screen that opened it is scanned again by the user.
    func showGuide(_ kind: PermissionKind, host: PermissionSheetHost = .main) {
        forgetPendingScan()
        settingsOpenFailed = nil
        openedSettingsFor = nil
        relaunching = false
        sheetHost = host
        sheet = .guide(kind)
    }

    func sheet(in host: PermissionSheetHost) -> PermissionSheet? { sheetHost == host ? sheet : nil }

    /// A dismiss callback from the old window must not close a guide transferred to the other window.
    func dismiss(in host: PermissionSheetHost) {
        guard sheetHost == host else { return }
        dismiss()
    }

    /// Not Now, Escape, a closed window or Done. Closing a guide is not remembered and drops any unstarted pending scan unless a relaunch
    /// is already under way.
    func dismiss() {
        sheet = nil
        settingsOpenFailed = nil
        openedSettingsFor = nil
        if !relaunching { forgetPendingScan() }
    }

    private func markIntroHandled() {
        defaults.set(true, forKey: Self.introKey)
        introDone = true
    }

    private func markScanAskHandled() {
        defaults.set(true, forKey: Self.scanAskKey)
        scanAskDone = true
    }

    // MARK: System Settings

    /// Opens the pane. A failed open is shown; a successful one proves nothing about access.
    @discardableResult
    func openSystemSettings(_ kind: PermissionKind) -> Bool {
        let opened = open(kind.settingsURL)
        settingsOpenFailed = opened ? nil : kind
        if opened { openedSettingsFor = kind }
        return opened
    }

    // MARK: Observations

    /// Re-reads the given permissions off the main actor. A newer refresh of the same permission wins.
    @discardableResult
    func refresh(_ kinds: [PermissionKind] = PermissionKind.allCases) -> Task<Void, Never> {
        let probes = probes
        var ids: [PermissionKind: Int] = [:]
        for kind in kinds {
            generations[kind, default: 0] += 1
            ids[kind] = generations[kind]
            if observations[kind] == nil { observations[kind] = .checking }
        }
        return Task {
            for kind in kinds {
                let result = await Task.detached { probes.observe(kind) }.value
                guard generations[kind] == ids[kind] else { continue }
                observations[kind] = result
                if kind == .fullDiskAccess, case .observed = result { accessObserved() }
            }
        }
    }

    /// Full Disk Access read Observed during the session (back from System Settings, a guide's Check Again): the first scan's question
    /// has nothing left to ask. While the Full Disk Access guide is open, `pendingScan` stays so its button can start the scan when
    /// clicked (B10 / G1); outside the guide it is dropped (PM2: granting never rescans on its own).
    private func accessObserved() {
        markScanAskHandled()
        if sheet != .guide(.fullDiskAccess) { forgetPendingScan() }
    }

    /// A reading taken here and now (launch): it wins over any refresh still under way.
    private func observe(_ kind: PermissionKind, _ result: PermissionObservation) {
        generations[kind, default: 0] += 1
        observations[kind] = result
    }

    /// The app became active again, which is also the return from System Settings (R9): both permissions are read again, so the
    /// pages' warnings and the Empty Trash notice follow what was just granted. It never rescans (PM2).
    @discardableResult
    func refreshOnActivation() -> Task<Void, Never> { refresh([.fullDiskAccess, .finderAutomation]) }

    /// An operation reported Finder Automation denied: look again instead of trusting an older reading.
    func noteAutomationDenied() { refresh([.finderAutomation]) }
}

// MARK: The first scan after a skipped step (R7)

/// What a scan control offers in its own place while `PermissionsState.asksBeforeScan` holds: scan now, remembered, or the guide with
/// the scan kept for the relaunch macOS offers (FX4).
struct ScanAccessAsk {
    let scanWithout: () -> Void
    let allow: () -> Void

    /// The pair for `permissions`, around the page's own scan: `Scan Without It` answers the question and scans; `Allow Full Disk Access`
    /// opens the guide and keeps `pending` for the relaunch. Nil when the question does not stand.
    @MainActor static func of(_ permissions: PermissionsState?, pending: PendingScan, scan: @escaping () -> Void) -> ScanAccessAsk? {
        guard let permissions, permissions.asksBeforeScan else { return nil }
        return ScanAccessAsk(scanWithout: {
            permissions.scanWithoutAccess()
            scan()
        }, allow: { permissions.allowAccess(thenScan: pending) })
    }
}

/// What a page whose scan left folders unread says about Full Disk Access (R8, spec PM3):
/// evidence before blame. Blocked names Full Disk Access as a possible fix and offers the guide; Not verified offers the guide without
/// naming it; Observed, or a probe that has not answered yet, keeps the pill and the sentence alone.
enum UnreadAccess: Equatable {
    case blocked, notVerified, observed, unknown

    init(_ observation: PermissionObservation) {
        switch observation {
        case .blocked: self = .blocked
        case .notVerified: self = .notVerified
        case .observed: self = .observed
        case .checking: self = .unknown
        }
    }

    /// `Review Permissions` in the toolbar (R1, R2, R3): only where the guide has something to do.
    var offersReview: Bool { self == .blocked || self == .notVerified }

    /// "Full Disk Access may fix that." after the sentence: only when the probe was refused.
    var blamesAccess: Bool { self == .blocked }
}

// MARK: The guide's app icon (T6)

/// What the Full Disk Access guide's app icon puts on the drag pasteboard: the bundle's file URL as Finder writes it (`NSURL`: the file
/// URL, the file names and the URL flavours), which System Settings' privacy lists read. SwiftUI's `.draggable` offered only
/// `public.url` and `public.file-url`, and the list did not take the drop (owner's real-window walk, 2026-12-21, release 0.17 R11).
enum AppIconDrag {
    static func writer(for bundle: URL) -> any NSPasteboardWriting { bundle as NSURL }

    /// Copy, link or generic: the list adds the app; a drop never moves or deletes it.
    static let operations: NSDragOperation = [.copy, .link, .generic]
}
