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

    /// Where the guide's last step says the scan runs once access is observed.
    var placeName: String { self == .boardSmartClean ? "the board" : screen.title }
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
    /// How long a pending scan waits for access, in this session or after the relaunch macOS offers (Quit & Reopen); later, nothing starts.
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
    /// Runs the scan `Allow Full Disk Access` asked for, once access is observed in this session (B10): `AppState.resumeScan`.
    @ObservationIgnored var resumesScan: @MainActor (PendingScan) -> Void = { _ in }
    @ObservationIgnored private var generations: [PermissionKind: Int] = [:]
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let probes: PermissionProbes
    @ObservationIgnored private let open: @MainActor (URL) -> Bool
    @ObservationIgnored private let now: () -> Date

    /// Checks and fixtures pass their own defaults, probes, opener and clock; the app uses the standard ones.
    init(defaults: UserDefaults = .standard, probes: PermissionProbes = .system,
         open: @escaping @MainActor (URL) -> Bool = { NSWorkspace.shared.open($0) }, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.probes = probes
        self.open = open
        self.now = now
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

    /// `Allow Full Disk Access`: the guide, and the scan to run once access is observed, in this session or after macOS quits and
    /// reopens TinySift (B10).
    func allowAccess(thenScan scan: PendingScan) {
        showGuide(.fullDiskAccess)
        defaults.set(["scan": scan.rawValue, "at": now()], forKey: Self.pendingScanKey)
        pendingScan = scan
    }

    /// The scan the guide's last step promises (FX4); nil when the guide was opened another way.
    private(set) var pendingScan: PendingScan?

    /// The kept scan no longer stands: it ran, the person scanned without access, or opened the guide another way.
    private func forgetPendingScan() {
        defaults.removeObject(forKey: Self.pendingScanKey)
        pendingScan = nil
    }

    /// The kept scan while its intent is recent (`pendingScanLifetime`); nil once it is older or none was asked for.
    private func recentPendingScan() -> PendingScan? {
        guard let stored = defaults.dictionary(forKey: Self.pendingScanKey), let raw = stored["scan"] as? String,
              let scan = PendingScan(rawValue: raw), let at = stored["at"] as? Date,
              (0...Self.pendingScanLifetime).contains(now().timeIntervalSince(at)) else { return nil }
        return scan
    }

    /// At launch, after `beginLaunch`: the pending scan when access is observed and the intent is recent, then forgotten either way, so it
    /// runs at most once and a quit days later starts nothing.
    func takePendingScan() -> PendingScan? {
        defer { forgetPendingScan() }
        guard let scan = recentPendingScan(), case .observed = observation(.fullDiskAccess) else { return nil }
        return scan
    }

    /// Opens the reusable guide. A guide opened this way never scans: only `Allow Full Disk Access` keeps a scan for access.
    func showGuide(_ kind: PermissionKind, host: PermissionSheetHost = .main) {
        forgetPendingScan()
        settingsOpenFailed = nil
        openedSettingsFor = nil
        sheetHost = host
        sheet = .guide(kind)
    }

    func sheet(in host: PermissionSheetHost) -> PermissionSheet? { sheetHost == host ? sheet : nil }

    /// A dismiss callback from the old window must not close a guide transferred to the other window.
    func dismiss(in host: PermissionSheetHost) {
        guard sheetHost == host else { return }
        dismiss()
    }

    /// Not Now, Escape, a closed window or Done. Closing a guide is not remembered, and keeps the scan `Allow Full Disk Access` asked
    /// for: it still runs if access comes within `pendingScanLifetime` (B10, owner 2026-12-21).
    func dismiss() {
        sheet = nil
        settingsOpenFailed = nil
        openedSettingsFor = nil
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
    /// has nothing left to ask, and the scan `Allow Full Disk Access` asked for runs now, once, with the guide closed if it is open
    /// (B10, owner 2026-12-21: the person pressed Scan already). A guide opened another way keeps no scan, so it never starts one.
    private func accessObserved() {
        markScanAskHandled()
        guard let scan = recentPendingScan() else { return }
        forgetPendingScan()
        if sheet == .guide(.fullDiskAccess) {
            sheet = nil
            settingsOpenFailed = nil
            openedSettingsFor = nil
        }
        resumesScan(scan)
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
    /// opens the guide and keeps `pending` until access is observed (B10). Nil when the question does not stand.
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
