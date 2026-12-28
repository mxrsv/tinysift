import Foundation
import TinyEngine

/// User-facing copy for the Apps screen and the uninstall review. Rust decides what an item is and
/// whether it may move; Swift explains it. Core's reasons are English fragments written for the CLI,
/// so the known ones are reworded here and CLI flags never reach the window.
enum UninstallCopy {
    static let busy = "Another operation is running, so nothing was moved. Try again when it finishes."
    static let confirmationUnavailable = ActionNotice(tone: .failure, text: "Couldn’t show the confirmation; nothing was moved.")
    /// Under the loading arc while core's gate is held elsewhere; the list is read again by itself, so nothing to press.
    static func listWaiting(_ operation: String?) -> String { "The list appears when \(operation ?? "the other task") finishes." }

    // MARK: Apps list

    /// `nil` means macOS has no record, which is not the same as never opened.
    static func lastUsed(days: UInt64?, running: Bool) -> String {
        if running { return "Now" }
        guard let days else { return "Not recorded" }
        switch days {
        case 0: return "Today"
        case 1: return "Yesterday"
        case 2..<7: return "\(days) days ago"
        case 7..<14: return "Last week"
        case 14..<31: return "\(days / 7) weeks ago"
        case 31..<61: return "Last month"
        case 61..<365: return "\(days / 30) months ago"
        default: return days < 730 ? "Last year" : "\(days / 365) years ago"
        }
    }

    /// Why the app cannot be reviewed here (part of macOS).
    static func blocked(_ reason: String) -> String {
        if reason.contains("system app") { return "Part of macOS, can’t be removed." }
        return sentence(reason.replacingOccurrences(of: " — refuse", with: ""))
    }

    /// Uninstall… asked to quit a running app first, and once that ended the review could not open (another scan, a list being read).
    static func reviewAfterQuitUnavailable(_ app: String) -> String {
        "The uninstall review for \(app) could not open now. Click Uninstall… again."
    }

    // MARK: Homebrew (D321)

    static let withHomebrew = "With Homebrew"
    static func installedWithHomebrew(_ token: String) -> String { "Installed with Homebrew as \(token)" }
    static let homebrewReview = "Choose what moves to the Trash. TinySift then has Homebrew take the app off its list."
    static func removingFromHomebrew(_ app: String) -> String { "Taking \(app) off Homebrew’s list…" }
    static func homebrewSummary(_ app: String) -> String { "Take “\(app)” off Homebrew’s list" }

    /// Why only Terminal removes this app, and the step. Nothing has moved.
    static func homebrewRefusal(_ refusal: FfiHomebrewRefusal, app: String) -> (title: String, text: String) {
        switch refusal {
        case .needsPassword: ("Homebrew needs your password to remove \(app).", terminalStep)
        case .moreThanTheApp: ("Homebrew removes more than the app for \(app).", terminalStep)
        case .neededByAnother: ("Another Homebrew app needs \(app).", "Homebrew removes it only after that app.")
        case .unreadable: ("TinySift can’t tell what Homebrew removes with \(app).", terminalStep)
        }
    }

    private static let terminalStep = "Run the command in Terminal. Homebrew deletes the app without the Trash."

    /// The result line while Homebrew's record is still there; nil once it is gone. `emptied`: the Trash was emptied since.
    static func homebrewLeft(_ outcome: FfiHomebrewOutcome, app: String, emptied: Bool) -> (title: String, text: String)? {
        switch outcome {
        case .removed: nil
        case .stillListed: ("Homebrew still lists \(app)", emptied ? "The app itself is gone." : "The app is in the Trash.")
        case .appPresent: ("Homebrew still lists \(app)", "An app is in its place again, so TinySift did not run Homebrew.")
        case .recordChanged: ("Homebrew still lists \(app)", "It might delete another copy of the app now, so TinySift did not run it.")
        case .unsure: ("Homebrew still lists \(app)", "TinySift can’t tell what Homebrew would remove now, so it did not run it.")
        }
    }

    /// Homebrew's own words, for the report.
    static func homebrewSaid(_ outcome: FfiHomebrewOutcome) -> String {
        guard case .stillListed(let detail) = outcome, !detail.isEmpty else { return "" }
        return "\n" + detail
    }

    static func homebrewRetryFailed(_ app: String, _ error: any Error) -> String {
        if case FfiError.Busy = error { return "Another operation is running. Try again when it finishes." }
        return "TinySift could not ask Homebrew to take \(app) off its list. \(ActionCopy.describe(error))"
    }

    static func expired(after seconds: UInt64?) -> String {
        "This review expired\(ActionCopy.lifetime(seconds)). Nothing was moved; review again."
    }

    /// The failure alone, where there is no room for its cause: the popover's Disk page.
    static let listFailed = "TinySift could not read the installed apps."

    static func listError(_ error: any Error) -> String {
        "\(listFailed) Nothing was changed. \(ActionCopy.describe(error))"
    }

    // MARK: Review

    enum Group: CaseIterable {
        case app, rebuilt, yourData, named, shown, unchecked

        var title: String {
            switch self {
            case .app: "App"
            case .rebuilt: "Rebuilt automatically"
            case .yourData: "Your data"
            case .named: "Under this app’s name"
            case .shown: "Shown, never moved"
            case .unchecked: "Could not be checked"
            }
        }

        var subtitle: String {
            switch self {
            case .app: ""
            case .rebuilt: "The app creates these again when needed."
            case .yourData: "Kept unless you check them. Gone from the app once emptied from the Trash."
            case .named: "Matched by name only. Kept unless you check them."
            case .shown: "Not provably this app’s alone."
            case .unchecked: "Something about these looks unsafe, so TinySift leaves them alone."
            }
        }

        /// The short tag beside a row, so the group never rests on colour alone.
        var tag: String {
            switch self {
            case .app: "APP"
            case .rebuilt: "CACHE"
            case .yourData: "DATA"
            case .named: "NAME"
            case .shown: "SHARED"
            case .unchecked: "UNVERIFIED"
            }
        }
    }

    static func group(of item: FfiUninstallItem) -> Group {
        switch item.ownership {
        case .app: .app
        case .cache: .rebuilt
        case .data: .yourData
        case .named: .named
        case .reportOnly: .shown
        case .uncertain: .unchecked
        }
    }

    /// The one line under a row: what a data item holds, or why an item is never moved.
    /// `app` is the name the list shows, for a folder the app names differently; `identifier` tells a part under the app's own identifier.
    static func note(for item: FfiUninstallItem, app: String? = nil, identifier: String? = nil) -> String? {
        switch item.ownership {
        case .reportOnly(let reason), .uncertain(let reason): return ownershipReason(reason)
        case .data: return dataPurpose(item.path)
        case .named: return namedNote(item.path, app: app, identifier: identifier)
        case .app, .cache: return nil
        }
    }

    static func ownershipReason(_ reason: String) -> String {
        switch reason {
        case "is a symbolic link": return "It is a symbolic link, so TinySift cannot be sure what it points to."
        case "its parent folder is not a real directory": return "Its folder is a link or not a real folder, so TinySift cannot be sure what it holds."
        case _ where reason.hasPrefix("name only starts with the bundle id"):
            return "Its name only starts with the app’s identifier; it may belong to a helper or another app."
        // Starts with the other app's name, which keeps its own capitals ("iTerm uses this name too").
        case _ where reason.hasSuffix(" uses this name too"): return reason + "."
        default: return sentence(reason)
        }
    }

    /// An app can name itself otherwise than its file: "Grok Build" declares "Cursor". The folder is spelled as the app declares it, so
    /// the note says whose name it is before what the folder usually holds. `com.acme.Paint.Share` can be a part of Paint or an app of its
    /// own that is not on this Mac, so it says only what its name shows.
    static func namedNote(_ path: String, app: String?, identifier: String? = nil) -> String? {
        let folder = (path as NSString).lastPathComponent
        if let identifier, folder.lowercased().hasPrefix(identifier.lowercased() + ".") {
            return "Its name starts with the app’s identifier; it may be a part of the app or an older version’s."
        }
        let same = app.map { $0.caseInsensitiveCompare(folder) == .orderedSame } ?? true
        let parts = [same ? nil : "“\(folder)” is a name \(app ?? "this app") uses for its own files.", namedPurpose(path).map { $0 + (same ? "" : ".") }]
        let words = parts.compactMap { $0 }
        return words.isEmpty ? nil : words.joined(separator: " ")
    }

    /// What a folder found by the app's name usually holds: only its place says so, hence "Usually".
    static func namedPurpose(_ path: String) -> String? {
        let purposes: [(folder: String, text: String)] = [
            ("/Library/Application Support/", "Usually settings, documents and sign-ins an app saved"),
            ("/Library/Caches/", "Usually files an app makes again when needed"),
            ("/Library/Logs/", "Usually records of what an app did"),
        ]
        return purposes.first { path.contains($0.folder) }?.text
    }

    /// What the standard Library folder an exact-name leftover sits in usually holds.
    static func dataPurpose(_ path: String) -> String? {
        let purposes: [(folder: String, text: String)] = [
            ("/Library/Application Support/com.apple.sharedfilelist/", "Its list of recent documents"),
            ("/Library/Application Support/", "Settings, documents and sign-ins the app saved"),
            ("/Library/Containers/", "The app’s own data and settings"),
            ("/Library/Preferences/", "Preferences"),
            ("/Library/Saved Application State/", "Open windows to restore"),
            ("/Library/HTTPStorages/", "Cookies and web sign-ins"),
            ("/Library/WebKit/", "Website data and sign-ins"),
            ("/Library/Cookies/", "Cookies and web sign-ins"),
            ("/Library/Application Scripts/", "Scripts the app can run"),
            ("/Library/Logs/", "Records of what the app did"),
            ("/Library/LaunchAgents/", "Starts something when you log in"),
        ]
        return purposes.first { path.contains($0.folder) }?.text
    }

    /// O1: without a readable bundle identifier only the app is listed, so the review is not complete.
    static func leftoversNotSearched(_ reason: String?) -> String {
        "Leftovers not searched: \(reason ?? "the app’s bundle identifier could not be read"). Only the app is listed, so files it left elsewhere are not shown here."
    }

    static func running(_ app: String) -> String {
        "\(app) is running. Quit it first, then check again. TinySift asks before it quits any app, and checks again right before each move."
    }

    static func runStateUnknown(_ app: String, detail: String) -> String {
        "TinySift could not check whether \(app) is running (\(detail)). Nothing can move until it can; check again."
    }

    static func appNotSelectable(_ item: FfiUninstallItem) -> String {
        if let held = item.heldBy { return CleanCopy.protection(held) + " The app cannot be uninstalled while that holds it." }
        return "The app itself cannot be moved: \(note(for: item) ?? "TinySift could not verify it")"
    }

    static func selectionSummary(count: Int, bytes: UInt64) -> String {
        "\(CleanCopy.items(count)) · \(CleanCopy.bytes(bytes)) selected"
    }

    static func selectionCaption(dataSelected: Int, hasData: Bool, expires: Date?) -> String {
        let data = dataSelected > 0 ? "Includes \(dataSelected) \(dataSelected == 1 ? "item" : "items") with your data. "
            : hasData ? "Your data stays unless you check it. " : ""
        let expiry = expires.map { "This review expires at \($0.formatted(date: .omitted, time: .shortened)); after that, review again." } ?? ""
        return data + expiry
    }

    static func moveTitle(_ count: Int) -> String { "Move \(CleanCopy.items(count)) to Trash…" }

    /// What the in-flight marker records and the relaunch notice prints.
    static func summary(app: String, count: Int, bytes: UInt64) -> String {
        "Uninstall “\(app)”: move \(CleanCopy.items(count)) (\(CleanCopy.bytes(bytes))) to Trash"
    }

    private static let confirmedPaths = 6

    /// `named` are the chosen folders found only by the app's name: the one part of the move that may not be the app's, so each is shown.
    static func confirmation(app: String, names: [String], bytes: UInt64, dataCount: Int, named: [String] = []) -> ConfirmationCopy {
        let data = dataCount > 0 ? ", including \(dataCount) with your data" : ""
        var copy = ConfirmationCopy(
            title: "Move “\(app)” to the Trash?",
            message: "\(CleanCopy.items(names.count)), \(CleanCopy.bytes(bytes))\(data). \(names.count == 1 ? "It stays" : "They stay") in the Trash until you empty it.",
            confirmLabel: "Move to Trash", isDestructive: false)
        guard !named.isEmpty else { return copy }
        copy.paths = Array(named.prefix(confirmedPaths))
        copy.pathsMore = named.count > confirmedPaths ? "and \(named.count - confirmedPaths) more" : nil
        copy.note = "Matched by name only. Cancel if \(named.count == 1 ? "this is" : "any of these is") not from “\(app)”."
        return copy
    }

    // MARK: Errors and refusals

    /// A preview could not be built. `listAgain` means the app list itself is out of date.
    static func previewError(_ error: any Error) -> (text: String, listAgain: Bool) {
        guard let ffi = error as? FfiError else {
            return ("TinySift could not review this app. Nothing was changed. \(error.localizedDescription)", false)
        }
        switch ffi {
        case .Busy: return ("Another operation is running, so this app was not reviewed. Check again when it finishes.", false)
        case .PreviewInvalid(let detail): return ("The app list is out of date (\(detail)). Nothing was changed; refresh the list.", true)
        case .UninstallRefused(let reason): return ("TinySift will not uninstall this app. \(refusal(reason))", false)
        default: return ("TinySift could not review this app. Nothing was changed. \(ActionCopy.describe(ffi))", false)
        }
    }

    /// Execution was refused before anything moved.
    static func executeError(_ error: FfiError) -> String {
        switch error {
        case .Busy: return busy
        case .InvalidInput(let detail): return "TinySift rejected the selection: \(detail). Nothing was moved; change the selection."
        case .ProtectionChanged: return "The list of kept paths changed, so nothing was moved. The review was rebuilt; check it again."
        case .UninstallRefused(let reason): return "Nothing was moved. \(refusal(reason)) The review was rebuilt; check it again."
        case .PreviewInvalid(let detail): return "This review can no longer be used (\(detail)). Nothing was moved. The review was rebuilt; check it again."
        default: return "Nothing was moved. \(ActionCopy.describe(error))"
        }
    }

    static func refusal(_ refusal: FfiUninstallRefusal) -> String {
        switch refusal {
        case .blocked(let reason): return blocked(reason)
        case let .unreadable(path, error): return "\(path) could not be read (\(error))."
        case .inconsistentPlan(let detail): return "The review did not match what is on disk (\(detail))."
        case .nothingSelected: return "Nothing was selected."
        case .notSelectable(_, let reason): return "An item in the review cannot be moved: \(reason)."
        case .executableUnknown: return "TinySift could not read the app’s process name, so it cannot check whether the app is running."
        case .appRunning(let app): return "\(app) is running. Quit it first; the review never quits it for you."
        case let .appCheckFailed(app, error): return "TinySift could not check whether \(app) is running (\(error))."
        case .duplicateBundleId: return "Another installed app now has the same identifier, so its leftovers may be shared."
        case let .nameClaimed(app, path):
            return "\(app) now uses the name “\((path as NSString).lastPathComponent)” too, so that folder may not be this app’s alone."
        case let .folderInUse(holder, path):
            return "“\(holder)” is using the folder “\((path as NSString).lastPathComponent)”. Quit it, or leave that folder unchecked."
        case .claimsUnknown: return "A folder of apps could not be read, so TinySift cannot rule out another app that uses the same folder name."
        case .inventoryUnavailable: return "The installed apps could not be listed, so a second copy of this app cannot be ruled out."
        }
    }

    /// Why a run stopped early; items after that point were not attempted.
    static func stopped(_ stop: FfiUninstallStop?) -> String? {
        let rest = " Items after that point were not attempted."
        switch stop {
        case nil: return nil
        case .cancelled?: return "Stopped because you asked." + rest
        case .automationDenied?: return CleanCopy.automationGuidance
        case .protectionChanged?: return "Stopped because the list of kept paths changed." + rest
        case .protectionUnavailable(let detail)?: return "Stopped because TinySift could not read its list of kept paths (\(detail))." + rest
        case .appRunning(let app)?: return "Stopped because \(app) started while items were moving." + rest
        case .appCheckFailed(let detail)?: return "Stopped because TinySift could not check whether the app is running (\(detail))." + rest
        }
    }

    /// The per-item line; "since the scan" reads "since you reviewed it" here.
    static func outcome(_ outcome: FfiItemOutcome) -> String {
        if case .skipped(.changed, let detail) = outcome {
            return "Skipped: it changed after you reviewed it, so TinySift left it where it was" + (detail.map { " (\($0))" } ?? "")
        }
        return CleanCopy.outcome(outcome)
    }

    static func reportTitle(_ report: FfiUninstallReport, app: String) -> String {
        let total = report.results.count
        if total > 0, report.movedCount == UInt64(total) { return "\(app) is in the Trash" }
        return "\(report.movedCount) of \(CleanCopy.items(total)) moved"
    }

    static func reportLine(_ report: FfiUninstallReport) -> String {
        guard report.movedCount > 0 else { return "Nothing was moved to the Trash." }
        return "\(CleanCopy.bytes(report.bytesMovedToTrash)) moved to the Trash. Emptying the Trash usually frees that space; local snapshots can keep some of it in use for a while."
    }

    // MARK: Hero

    static let appsRules = "Uninstall moves an app and the files it alone owns to the Trash. You choose every file that holds your data; shared files are shown but never moved."

    static func inApps(_ count: Int) -> String { "in \(count) \(count == 1 ? "app" : "apps")" }
    static func runningCount(_ count: Int) -> String { "\(count) running" }
    static func others(_ count: Int) -> String { "\(count) \(count == 1 ? "other" : "others")" }

    /// "Discord uninstalled" only when the app itself went to the Trash; an unconfirmed run says so.
    static func payoffCaption(_ app: String, figures: HeroFigures.Uninstall?) -> String {
        guard let figures else { return "\(app): result unknown" }
        return figures.appMoved ? "\(app) uninstalled" : "\(app) is still installed"
    }

    /// "5 · 640 MB" under the payoff bar.
    static func part(_ part: HeroFigures.Uninstall.Part) -> String { "\(part.count) · \(CleanCopy.bytes(part.bytes))" }

    /// The payoff's ⓘ after "moved to the Trash".
    static func payoffRecovery(_ report: FfiUninstallReport) -> String {
        report.movedCount == 0 ? reportLine(report) : reportLine(report) + " What moved stays in the Trash until you empty it."
    }

    /// The payoff, spoken in one line.
    static func payoffSummary(_ app: String, figures: HeroFigures.Uninstall) -> String {
        let lead = "\(payoffCaption(app, figures: figures)). \(CleanCopy.bytes(figures.movedBytes)) moved to the Trash, \(CleanCopy.items(figures.moved.count))"
        let rest: [String?] = [
            figures.notMoved.count > 0 ? "\(CleanCopy.items(figures.notMoved.count)) not moved" : nil,
            figures.unselectedData.count > 0 ? "\(CleanCopy.items(figures.unselectedData.count)) of your data not selected" : nil,
            figures.leftInPlace > 0 ? "\(CleanCopy.items(figures.leftInPlace)) left in place" : nil,
        ]
        return ([lead] + rest.compactMap { $0 }).joined(separator: ", ")
    }

    /// The result line's words: what went and, once the app itself did, how much of the person's data is still here. A folder another app
    /// may own is not counted as theirs.
    /// `emptied`: the Trash was emptied since.
    static func movedLine(_ payoff: UninstallPayoff, figures: HeroFigures.Uninstall, emptied: Bool = false,
                          offHomebrew: Bool = false) -> String {
        let moved = "\(CleanCopy.bytes(figures.movedBytes)) moved\(emptied ? " · the Trash was emptied" : " to the Trash")"
            + (offHomebrew ? " · removed from Homebrew" : "")
        guard figures.appMoved, payoff.leftBytes > 0 else { return moved }
        return "\(moved) · \(CleanCopy.bytes(payoff.leftBytes)) of its data left"
    }

    static let leftTitle = "Left on this Mac"
    static let leftText = "TinySift did not move these. Each row says why."

    static func notSelected(_ count: Int) -> String {
        "\(CleanCopy.items(count)) \(count == 1 ? "was" : "were") not selected and \(count == 1 ? "stays" : "stay") where \(count == 1 ? "it is" : "they are")."
    }

    static func unknownOutcome(_ summary: String) -> ActionNotice {
        ActionNotice(tone: .unknown, text: "TinySift could not confirm the result of: \(summary). Check the Trash and the app’s folder before trying again; nothing is repeated automatically.")
    }

    static let unknownDetail = "TinySift could not confirm what was moved. Check the Trash and the app’s folder before trying again; nothing is repeated automatically."

    private static func sentence(_ fragment: String) -> String {
        guard let first = fragment.first else { return fragment }
        let text = first.uppercased() + fragment.dropFirst()
        return text.hasSuffix(".") ? text : text + "."
    }
}
