import Foundation

/// The two macOS permissions TinySift explains. They are independent: neither replaces the other, and neither
/// replaces preview, selection or confirmation.
enum PermissionKind: String, CaseIterable, Identifiable, Sendable {
    case fullDiskAccess, finderAutomation

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fullDiskAccess: "Full Disk Access"
        case .finderAutomation: "Finder Automation"
        }
    }

    var symbol: String {
        switch self {
        case .fullDiskAccess: "externaldrive.badge.checkmark"
        case .finderAutomation: "folder.badge.gearshape"
        }
    }

    /// The Privacy & Security pane. A convenience only: the guide always spells out the manual route too.
    var settingsURL: URL {
        switch self {
        case .fullDiskAccess: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!
        case .finderAutomation: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!
        }
    }
}

/// What a check could establish, with the scope of the check. Never an app-owned on/off flag.
enum PermissionObservation: Equatable, Sendable {
    case checking
    case observed(String)
    case blocked(String)
    case notVerified(String)

    var label: String {
        switch self {
        case .checking: "Checking…"
        case .observed: "Access observed"
        case .blocked: "Access blocked"
        case .notVerified: "Not verified"
        }
    }

    /// Shape differs per state, so colour is never the only signal.
    var symbol: String {
        switch self {
        case .checking: "ellipsis.circle"
        case .observed: "checkmark.circle"
        case .blocked: "xmark.circle"
        case .notVerified: "questionmark.circle"
        }
    }

    var scope: String? {
        switch self {
        case .checking: nil
        case .observed(let text), .blocked(let text), .notVerified(let text): text
        }
    }
}

/// English copy for the introduction, the guides, Settings and the in-context warnings.
enum PermissionCopy {
    /// Both permissions list the app by its display name: TinySift Dev locally, TinySift when distributed.
    static let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "TinySift Dev"

    static let introTitle = "Set up permissions"
    static let introLead = "Some file operations need permission from macOS."
    static let introNote = "You can set this up later from Settings (⌘,), and Storage and Clean still work without it."

    static func summary(_ kind: PermissionKind) -> String {
        switch kind {
        case .fullDiskAccess: "Lets scans read protected folders, so totals can be complete. Scanning only reads."
        case .finderAutomation: "Lets TinySift ask Finder to empty the Trash when you choose that, and to move an uninstalled app’s items to the Trash."
        }
    }

    static func lead(_ kind: PermissionKind) -> String {
        switch kind {
        case .fullDiskAccess:
            "macOS keeps some folders private. With Full Disk Access, TinySift can read them when it scans."
        case .finderAutomation:
            "Emptying the Trash, and Uninstall’s moves to the Trash, go through Finder, so macOS asks whether TinySift may control Finder. Clean moves items to the Trash itself."
        }
    }

    static func facts(_ kind: PermissionKind) -> [String] {
        switch kind {
        case .fullDiskAccess: [
            "It opens protected folders, which can hold private app data.",
            "Without it, some folders may be left out and scan totals can be incomplete.",
            "Scanning reads files and changes nothing. Cleanup still needs its own review and confirmation.",
            "It cannot promise every file: ownership, ACLs and unavailable volumes can still block a read."]
        case .finderAutomation: [
            "macOS shows its own prompt when a confirmed operation first needs Finder. TinySift never asks at launch or while scanning.",
            "Uninstall moves items to the Trash through Finder; Clean’s moves skip Finder. Either way, they stay in the Trash until it is emptied. Permanent deletion, pruning, emptying the Trash and runtime removal cannot be undone.",
            "If you decline, remaining Finder work stops. Earlier successful removals are not undone; the report keeps each outcome and nothing is retried.",
            "Turning it on later does not replay anything: scan again and confirm again."]
        }
    }

    /// `resumes`: the scan `Allow Full Disk Access` asked for (R7), which runs once access is observed, here or after a relaunch (B10); the last step says so.
    static func steps(_ kind: PermissionKind, resumes: PendingScan? = nil) -> [String] {
        switch kind {
        case .fullDiskAccess: [
            "In System Settings → Privacy & Security → Full Disk Access, turn on \(appName). If it is not listed, drag the icon below into the list, or click + and add \(appName) from \(bundleLocation).",
            "If macOS offers to quit and reopen \(appName), do it when nothing is running. Reopening discards old previews.",
            resumes.map { "Come back here, or let macOS quit and reopen \(appName): once access is observed, it returns to \($0.placeName) and runs the scan you asked for." }
                ?? "Come back and choose Check Again. Granting access never starts a scan by itself."]
        case .finderAutomation: [
            "Choose Open System Settings, or open System Settings → Privacy & Security → Automation yourself.",
            "Find \(appName) in the list and turn on Finder under it.",
            "Come back and choose Check Again, then scan and review again before moving anything."]
        }
    }

    /// Where the running app lives, so a user adding it by hand picks the right copy.
    static var bundleLocation: String {
        (Bundle.main.bundlePath as NSString).abbreviatingWithTildeInPath
    }

    static func manualPath(_ kind: PermissionKind) -> String {
        switch kind {
        case .fullDiskAccess: "System Settings → Privacy & Security → Full Disk Access → \(appName)"
        case .finderAutomation: "System Settings → Privacy & Security → Automation → \(appName) → Finder"
        }
    }

    static let identityNote = "Grant this to \(appName), not to Terminal. A development build and the released app are separate entries."

    // MARK: Observations

    static func fullDiskObserved(_ folder: String) -> String {
        "TinySift could read \(folder). That checks one location only; it does not show that Full Disk Access is on or that scans will be complete."
    }

    static func fullDiskBlocked(_ folder: String) -> String {
        "macOS refused a read of \(folder). Folders that need Full Disk Access may be left out of scans."
    }

    static let fullDiskUnknown = "No protected folder was available to test, so this cannot be confirmed. A scan still reports what it could not read."
    static let finderObserved = "macOS reports that TinySift may control Finder."
    static let finderBlocked = "macOS reports that controlling Finder is turned off for TinySift."
    static let finderNotAsked = "macOS has not been asked yet. It asks when a confirmed operation first needs Finder."
    static let finderNotRunning = "Finder is not running, so this cannot be checked."

    static func finderOther(_ status: Int32) -> String { "macOS answered with status \(status), so this is not verified." }

    // MARK: Warnings at the point of use

    static func finderConsent(blocked: Bool, removesForGood: Bool, emptiesTrash: Bool) -> String {
        let access = blocked ? "macOS reports that controlling Finder is turned off for TinySift."
            : "macOS may ask whether TinySift can control Finder when you confirm."
        let route = emptiesTrash ? "Finder empties the Trash; emptied items cannot be put back."
            : "Finder moves the reviewed items to the Trash, where they stay until it is emptied."
        let stopped = removesForGood ? "If access is denied, remaining Finder work stops; earlier successful removals are not undone."
            : "If access is denied, remaining moves stop. Nothing is retried or deleted permanently."
        return "\(access) \(route) \(stopped)"
    }

    static let dragHint = "Drag this icon into the Full Disk Access list."
    static let revealApp = "Show in Finder"

    static let scanWarningAction = "Review Permissions"
    static let reviewHelp = "How to let TinySift read the folders it left out"

    // MARK: A result with folders left unread (R1–R3, R8)

    /// R1's tooltip: "TinySift couldn’t read part of Mail Attachments, App Caches and 4 more." with "Full Disk Access may fix that." only
    /// when the probe was refused (R8). Two names at most, as Large Files names folders.
    static func unreadPart(_ names: [String], blamesAccess: Bool) -> String {
        let named: String
        switch names.count {
        case 0: named = "some folders"
        case 1, 2: named = names.joined(separator: " and ")
        default: named = "\(names.prefix(2).joined(separator: ", ")) and \(names.count - 2) more"
        }
        return "TinySift couldn’t read part of \(named)." + (blamesAccess ? " Full Disk Access may fix that." : "")
    }

    // MARK: The first scan after a skipped step (R7)

    static let scanWithoutIt = "Scan Without It"
    /// VoiceOver's hint for `Scan Without It`, which comes before the button that names what "it" is. The button's name stays its
    /// visible words, so a spoken command finds it (WCAG 2.5.3, label in name).
    static let scanWithoutItHint = "Scans without Full Disk Access"
    static let allowFullDisk = "Allow Full Disk Access"
    /// The board's first-scan popover under Smart Clean's tile (widget-board D32, the first-scan draft).
    static let boardScanAsk = "Without it, some folders may be left out and scan totals can be incomplete. Scanning only reads."

    // MARK: Empty Trash after a Large Files move (R4)

    static let openAutomationSettings = "Open Automation Settings"
    static let finderTurnedOff = "macOS has turned off TinySift’s control of Finder."
    static let trashNotEmptied = "The Trash wasn’t emptied: macOS hasn’t let TinySift ask Finder to empty it."

    static func unreadableFolders(_ count: UInt64) -> String {
        "\(count.formatted()) \(count == 1 ? "folder" : "folders") could not be read, so \(count == 1 ? "its size" : "their sizes") and this total are lower bounds. Permissions are one possible cause."
    }

    static let cleanUnreadable = "Some entries could not be read during the scan, so those sizes are incomplete. Permissions are one possible cause."

    static let folderUnavailableTitle = "Folder unavailable"
    static let folderUnavailableText = "macOS refused access to this folder, so TinySift has no size for it. Nothing was changed. Permissions are one possible cause."

    /// Rust reports the operating-system text of a failed read. Only a refusal reads as a permission problem;
    /// anything else stays an ordinary failure.
    static func deniesAccess(_ message: String) -> Bool {
        message.contains("Operation not permitted") || message.contains("Permission denied")
    }

    /// A refused read in words, from core's text of it (`failed to read /p: Operation not permitted (os error 1)`); nil for any other
    /// failure, a refusal that names no read (a signal to a process) included. Full Disk Access is offered only for what it opens: a
    /// folder in the home that macOS itself refused. Outside the home the refusal is System Integrity Protection's, and
    /// `Permission denied` is the file's own mode; neither changes with that switch.
    static func readRefusal(_ detail: String, home: String = NSHomeDirectory()) -> String? {
        guard deniesAccess(detail), let read = detail.range(of: "read "),
              let end = detail.range(of: ": Operation not permitted") ?? detail.range(of: ": Permission denied"),
              read.upperBound < end.lowerBound else { return nil }
        let path = String(detail[read.upperBound..<end.lowerBound])
        guard path.hasPrefix("/") || path.hasPrefix("~/") else { return nil }
        let shown = path.hasPrefix("/") ? CleanReviewPresentation.abbreviate(path, home: home) : path
        let refused = "macOS didn’t let TinySift read \(shown)."
        guard shown.hasPrefix("~"), detail.contains("Operation not permitted") else { return refused }
        return "\(refused) \(allowFullDisk), then scan again."
    }

    // MARK: Guide actions

    static let openSettings = "Open System Settings"
    static let notNow = "Not Now"
    static let done = "Done"
    static let checkAgain = "Check Again"
    static let setUp = "Set Up Permissions"

    static func openedSettingsFallback(_ kind: PermissionKind) -> String {
        "System Settings did not open the right pane. Open it yourself: \(manualPath(kind))."
    }
}
