import Foundation
import TinyEngine

// The Browsers page's words (B12, B17, B18, B28, B32, B34; mock
// direction A). Figures come from the page model; nothing here counts.
//
// Public API
//   BrowsersCopy.shortName(_:name:)        "Chrome" for Google Chrome: the toolbar, the quit line and the extension button
//   BrowsersCopy.figure(_:)                a byte figure as the number and its unit, for the large figure with a smaller unit
//   BrowsersCopy.cleanParts(_:)            the Clean button's figure in the toolbar's parts: the bytes with their mark, then the counts
//   BrowsersCopy.cleanFigure(_:)           the same as the button writes it: "2.2 GB · 492 cookies · 48 history entries"
//   BrowsersCopy.confirmation(...)         the ConfirmDialog of a Clean that takes cookies or history (B2, B18)
//   BrowsersCopy.cleaned(bytes:cookies:history:)
//                                          the notice after a Clean: "Cleaned 2.2 GB · 492 cookies · 48 history entries"
//   BrowsersCopy.extensionFlag(_:now:)     an extension's quiet line: Disabled, Not updated in 1 year, or when it was updated (B17)
//   BrowsersCopy.tabs*, closedTab(_:)      the Open tabs card and its notice (B14, B22)

enum BrowsersCopy {
    static let title = "Browsers"
    static let spaceTitle = "Space"
    static let offlineTitle = "Offline site data"
    static let privacyTitle = "Privacy"
    static let extensionsTitle = "Extensions"
    static let notSignedIn = "Not signed in"
    static let nothingToClean = "Nothing to clean"
    static let offlineNote = "Sites download it again; files you saved for offline use go too"
    static let staysSignedIn = "You stay signed in to sites you used in 90 days"
    /// The privacy writes while they go, after the cache run (`PageCleanRunNotice`).
    static let writingPrivacy = "Clearing cookies and history…"
    /// Stop ended the Clean before its privacy writes: cookies and history were not touched.
    static let privacyStayed = "Stopped before cookies and history were cleared, so they stay."
    static let historyOld = "History older than 90 days"
    static let onThisMac = "on this Mac only"
    static let noHistory = "This profile keeps no history, so only cookies unused for 90 days count"
    static let safariHistory = "History is cleared in Safari: History › Clear History"
    static let safariCookies = "TinySift does not clean Safari’s cookies yet"
    static let notSupported = "TinySift does not read this browser’s cookies yet"
    static let privacyUnread = "TinySift could not read this profile’s cookies"
    static let safariExtensions = "Safari extensions live inside apps: remove the app to remove one"
    static let noExtensions = "No extensions in this profile"
    static let accessTitle = "Full Disk Access needed"
    static let accessDetail = "macOS keeps this browser’s data private until you allow it."
    static let accessAction = "Open Settings"
    /// The sheet's one sentence when macOS let it read no browser: every name up to three, then the first two and how many more.
    static func accessDetail(_ browsers: [String]) -> String {
        let named = browsers.count > 3 ? browsers.prefix(2) + ["\(browsers.count - 2) more"] : browsers[...]
        let list = named.count < 2 ? named.joined() : "\(named.dropLast().joined(separator: ", ")) and \(named.last ?? "")"
        return "macOS keeps \(list) private until you allow it."
    }
    /// The same place once macOS grants the access, before the scan that uses it.
    static let accessAllowedTitle = "Full Disk Access allowed"
    static let accessAllowedDetail = "Scan again to read your browsers."
    /// What stands for a private profile: the access it needs, or that the list is from before the access was granted.
    static func lockedWords(allowed: Bool) -> String { allowed ? "Not read yet" : accessTitle }
    static let aiModelTitle = "On-device AI model"
    static let aiModelDetail = "Turn off On-device AI in Chrome’s settings. Chrome then deletes the model and does not download it again."
    static let aiModelAction = "Open Chrome Settings"
    /// Chrome's settings searched for the switch: the search finds it on whichever page Chrome puts it (System, AI innovations).
    static let aiSettingsURL = URL(string: "chrome://settings/?search=On-device%20AI")
    static let unread = "—"
    static let trackers = "Trackers"
    static let notUsed = "Not used in 90 days"
    static let kept = "Kept"
    /// Why a running browser's parts wait: the quit line's second line, and the board sheet's offline part.
    static func quitToClean(_ browser: String) -> String { "Quit \(browser) to clean it." }
    static let scanTitle = "See what each browser keeps"
    static let noBrowsers = "No browsers found"
    /// A scan under way with no list yet: before core names a browser, then the browser it reads, in the toolbar's words.
    static let scanningBrowsers = "Scanning browsers…"
    static func scanning(_ browser: String) -> String { "Scanning \(browser)…" }
    static let scanFailed = "The scan couldn’t finish"

    /// The quit line's button is off: the app cannot name the one running copy of the browser to ask (none in the last process
    /// sample, an edition, no launch time to match).
    static func quitUnlisted(_ browser: String) -> String { "TinySift can’t tell which \(browser) to quit. Quit it from its own menu." }

    /// The quit line's button is off: macOS lists several copies of the browser (another tool may have started one), and core waits
    /// for every one of them, so quitting one would not let Clean run.
    /// The quit line's button after a quit: macOS lists no copy any more, yet core still counts a process of the browser (a copy another
    /// tool started without a window, a helper still ending).
    static func quitLeftover(_ browser: String) -> String {
        "\(browser) quit, but another copy of it still runs, perhaps started by another tool without a window. Scan again once it ends."
    }

    /// A Clean quit these browsers and then cleaned nothing: a later quit was declined or failed, or nothing was left to take.
    static func quitButNothingCleaned(_ browsers: [String]) -> String {
        "\(names(browsers)) \(browsers.count == 1 ? "was" : "were") quit, but nothing was cleaned."
    }

    /// `Chrome`, `Chrome and Brave`, `Chrome, Brave and Arc`.
    static func names(_ list: [String]) -> String {
        switch list.count {
        case 0: return ""
        case 1: return list[0]
        default: return list.dropLast().joined(separator: ", ") + " and " + list[list.count - 1]
        }
    }

    static func quitCopies(_ browser: String, count: Int) -> String {
        "\(count) copies of \(browser) are running; another app may have started one. Quit them yourself, then scan again."
    }

    // MARK: Open tabs (B14, B22, B26)

    static let tabsTitle = "Open tabs"
    static let firefoxTabs = "Firefox does not let other apps list its tabs"
    static let noTabs = "No open tabs"
    static let allowDetail = "macOS asks once for each browser."
    static let allowAction = "Allow…"
    static let tryAgain = "Try Again"
    static let refresh = "Refresh"
    static let closeTab = "Close Tab"
    static let fewer = "Show fewer"
    static let readingTabs = "Reading tabs…"

    static func tabsCount(_ count: Int, in browser: String) -> String { "\(count.formatted(.number)) in \(browser)" }
    static func notOpen(_ browser: String) -> String { "\(browser) is not open" }
    static func allowTitle(_ browser: String) -> String { "Allow TinySift to list \(browser)’s tabs" }
    static func deniedTitle(_ browser: String) -> String { "TinySift may not list \(browser)’s tabs" }
    /// Automation lists the app by its display name: TinySift Dev locally, TinySift when distributed.
    static func deniedDetail(_ browser: String) -> String {
        "Turn on \(browser) under \(PermissionCopy.appName) in Privacy & Security › Automation."
    }
    static func tabsNoAnswer(_ browser: String) -> String { "\(browser) did not answer. Try again in a moment." }
    static func tabsUnread(_ browser: String) -> String { "TinySift could not read \(browser)’s tabs." }
    static func tabsAccessUnknown(_ browser: String, code: Int32) -> String {
        "macOS did not say whether TinySift may list \(browser)’s tabs (\(code))."
    }
    static func closeNoAnswer(_ browser: String) -> String { "\(browser) did not answer, so the tab may still be open." }
    /// A close past the page's deadline: the browser may still close it, and then Undo is offered.
    static func closeUnconfirmed(_ browser: String, title: String) -> String { "Couldn’t confirm \(browser) closed \(title)" }
    /// The tab was not where the list had it any more (moved, closed in the browser, or another address there): nothing closed.
    static func tabGone(_ title: String) -> String { "\(title) was no longer there, so nothing was closed" }
    /// The in-flight marker's line for a close and an Undo: what the app was doing if it stopped midway.
    static func closeSummary(_ title: String, in browser: String) -> String { "Close the tab “\(title)” in \(browser)" }
    static func reopenSummary(_ count: Int) -> String { count == 1 ? "Open a closed tab again" : "Open \(count) closed tabs again" }
    /// Undo's tooltip: a tab is not tied to a profile, so the browser opens it in the profile it used last, as the extension button says.
    static func reopenHelp(_ browsers: [String]) -> String {
        let names = browsers.map { "\($0)’s" }
        return names.count <= 1 ? "Opens in \(names.first ?? "the browser’s") last used profile"
            : "Opens in \(names.dropLast().joined(separator: ", ")) and \(names[names.count - 1]) last used profiles"
    }
    static func closeFailed(_ browser: String) -> String { "\(browser) did not close the tab." }
    static func moreTabs(_ count: Int) -> String { "\(count.formatted(.number)) more" }
    static func closeLabel(_ title: String) -> String { "Close \(title)" }
    static func closedTab(_ title: String) -> String { "Closed \(title)" }
    static func closedTabs(_ count: Int) -> String { "Closed \(count.formatted(.number)) tabs" }
    static func reopenFailed(_ count: Int) -> String {
        count == 1 ? "The tab could not be opened again." : "\(count.formatted(.number)) tabs could not be opened again."
    }

    static func rebuilds(_ browser: String) -> String { "\(browser) rebuilds these as you browse" }
    static func removeIn(_ browser: String) -> String { "Remove in \(browser)" }
    /// The extension button's tooltip: the browser opens the extension's page, in the profile only when it starts with it (B17).
    static func removeHelp(_ browser: String) -> String {
        "Opens this extension’s page in \(browser). If \(browser) is already open, the page opens in the profile you used last."
    }

    /// The page's short name for a browser: what its quit line and buttons say.
    static func shortName(_ kind: FfiBrowserKind, name: String) -> String {
        switch kind {
        case .chrome: "Chrome"
        case .edge: "Edge"
        case .arc, .brave, .vivaldi, .opera, .safari, .firefox: name
        }
    }

    /// "1.8 GB" as ("1.8", "GB"); a figure part of which could not be read is a floor, its `+` after the unit: ("1.8", "GB+").
    static func figure(_ bytes: UInt64, floor: Bool = false) -> (number: String, unit: String) {
        let text = bytes == 0 ? zero : CleanCopy.bytes(bytes)
        let trail = CleanSizeMark.floor(floor).trail
        guard let space = text.lastIndex(of: " ") else { return (text + trail, "") }
        return (String(text[..<space]), String(text[text.index(after: space)...]) + trail)
    }

    /// A byte figure; nothing reads "0 MB", as the rows beside it count in megabytes (mock `MBs`).
    static func bytes(_ bytes: UInt64, floor: Bool = false) -> String { CleanSizeMark.floor(floor).write(bytes == 0 ? zero : CleanCopy.bytes(bytes)) }

    static var zero: String { "0 \(ResourceFormat.mb)" }

    /// A count in this Mac's format, as the byte figures beside it are.
    static func count(_ value: UInt64) -> String { value.formatted(.number) }

    static func cookies(_ value: UInt64) -> String { "\(count(value)) \(value == 1 ? "cookie" : "cookies")" }

    static func historyEntries(_ value: UInt64) -> String { "\(count(value)) \(value == 1 ? "history entry" : "history entries")" }

    /// What a privacy write takes, in counts, only the parts it takes: "492 cookies · 48 history entries" (B28).
    static func privacyParts(cookies taken: UInt64, history: UInt64) -> [String] {
        [taken > 0 ? cookies(taken) : nil, history > 0 ? historyEntries(history) : nil].compactMap { $0 }
    }

    /// The Clean button's figure in the toolbar's parts: the bytes with their mark, then cookies, then history entries, whichever it
    /// takes (mock `primary`).
    static func cleanParts(_ plan: BrowsersCleanPlan) -> (figure: CleanFigure?, more: [String]) {
        (plan.bytes > 0 ? CleanFigure(bytes: plan.bytes, mark: .floor(plan.isFloor)) : nil,
         privacyParts(cookies: plan.cookies, history: plan.historyEntries))
    }

    /// The same as the button writes it: "2.2 GB · 492 cookies · 48 history entries".
    static func cleanFigure(_ plan: BrowsersCleanPlan) -> String? {
        let parts = cleanParts(plan)
        return LookToolbarPrimary.written(figure: parts.figure?.text, more: parts.more)
    }

    /// The confirmation of a Clean with Privacy ticked: the cookies and history it takes, and, when it takes cookies, that the person
    /// stays signed in (B2). `base` is the Clean path's own confirmation of the ticked caches, when there are any; its title and action stay.
    static func confirmation(_ base: ConfirmationCopy?, plan: BrowsersCleanPlan) -> ConfirmationCopy {
        let history = "\(historyEntries(plan.historyEntries)) older than 90 days"
        var privacy: String
        switch (plan.cookies > 0, plan.historyEntries > 0) {
        case (true, true): privacy = "\(cookies(plan.cookies).capitalizedFirst) go, with \(history), \(onThisMac)"
        case (false, true): privacy = "\(history.capitalizedFirst) go, \(onThisMac)"
        default: privacy = "\(cookies(plan.cookies).capitalizedFirst) go"
        }
        privacy += "."
        if plan.cookies > 0 { privacy += " \(staysSignedIn)." }
        guard let base else {
            let taken = privacyParts(cookies: plan.cookies, history: plan.historyEntries)
            return ConfirmationCopy(title: "Clean \(taken.isEmpty ? cookies(0) : taken.joined(separator: " and "))?", message: privacy,
                                    confirmLabel: "Clean", isDestructive: false)
        }
        return ConfirmationCopy(title: base.title, message: [base.message, privacy].joined(separator: " "), confirmLabel: base.confirmLabel,
                                isDestructive: base.isDestructive, cancelLabel: base.cancelLabel, detail: base.detail)
    }

    /// The notice after a Clean: "Cleaned 2.2 GB · 492 cookies · 48 history entries", what the run and the writes took.
    static func cleaned(bytes cleaned: UInt64, cookies taken: UInt64, history: UInt64 = 0) -> String {
        let parts = [cleaned > 0 ? bytes(cleaned) : nil].compactMap { $0 } + privacyParts(cookies: taken, history: history)
        return parts.isEmpty ? "Nothing was cleaned" : "Cleaned \(parts.joined(separator: " · "))"
    }

    /// The notice after Undo of a privacy write: "Put back 492 cookies · 48 history entries".
    static func putBack(cookies back: UInt64, history: UInt64) -> String? {
        let parts = privacyParts(cookies: back, history: history)
        return parts.isEmpty ? nil : "Put back \(parts.joined(separator: " · "))"
    }

    /// The in-flight marker's line for the privacy writes and their Undo.
    static func privacySummary(_ profiles: Int) -> String {
        "Clean cookies and history in \(profiles) browser \(profiles == 1 ? "profile" : "profiles")"
    }

    static func privacyUndoSummary(_ profiles: Int) -> String {
        "Put back cookies and history in \(profiles) browser \(profiles == 1 ? "profile" : "profiles")"
    }

    /// Why a privacy write or its Undo changed nothing, or stopped partway (core's refusals; its text is diagnostic only).
    static func privacyError(_ error: any Error, browser: String) -> String {
        switch error as? FfiError {
        case .BrowserPrivacyRefused(let refusal)?:
            switch refusal {
            case .running: return "Quit \(browser) to clean its cookies."
            case .runningUnknown: return "TinySift could not tell whether \(browser) is open, so nothing was changed."
            case .unsupported: return "\(browser)’s cookies can’t be cleaned in this version."
            case .changed: return "A file of \(browser) changed while cleaning. Nothing was changed; try again."
            case .backup: return "The backup could not be made or found, so nothing was changed."
            case .undoStore: return "TinySift could not keep or read the Undo record."
            case .nothingToUndo: return "There is nothing to undo."
            case .expired: return "Undo ended with the last scan."
            case .unfinished: return "That clean did not finish. Its backup is in the Trash."
            case .changedSinceClean: return "\(browser) changed its files since the clean, so nothing was put back."
            }
        case .BrowserPrivacyFailed?: return "Cleaning \(browser)’s cookies stopped partway. Undo puts back what changed."
        case .PreviewInvalid?: return "This scan’s figures are out of date. Scan again."
        default: return CleanCopy.error(error, during: .execute).message
        }
    }

    /// Why an Undo of a privacy write put nothing back, or only part. Core keeps a partial restore's record, so pressing Undo again
    /// puts back the rest (its `Operation` error: some files may be back already).
    static func privacyUndoError(_ error: any Error, browser: String) -> String {
        switch error as? FfiError {
        case .BrowserPrivacyRefused(.running)?: return "Quit \(browser) to put back its cookies and history."
        case .BrowserPrivacyRefused?: return privacyError(error, browser: browser)
        case .Operation?: return "Putting back \(browser)’s files stopped partway; some may be back already."
        default: return "\(browser)’s files were not put back. \(ActionCopy.describe(error))"
        }
    }

    /// Scan Again's tooltip after a notice whose Undo can be tried again was closed: the scan ends that Undo.
    static let scanEndsUndo = "Scan Again. This ends the Undo that did not finish; what was not put back stays cleaned."

    /// Clean's tooltip while Undo is offered and the plan holds a running browser (D2): cleaning quits it and scans again, which ends Undo.
    static func quitEndsUndo(_ browser: String) -> String {
        "Close the notice first: cleaning quits \(browser) and scans again, which ends Undo."
    }

    static func failed(_ count: UInt64) -> String { "\(count) \(count == 1 ? "item" : "items") could not be cleaned" }

    /// An extension's quiet line (B17): never "Unused".
    static func extensionFlag(_ item: FfiBrowserExtension) -> String {
        if item.disabled { return "Disabled" }
        if item.stale { return "Not updated in 1 year" }
        if let updated = item.updatedAt { return "Updated \(month(updated))" }
        if let installed = item.installedAt { return "Installed \(month(installed))" }
        return item.source == .unpacked ? "Loaded unpacked" : ""
    }

    private final class MonthFormatterBox: @unchecked Sendable {
        private let lock = NSLock()
        private let formatter: DateFormatter = {
            let created = DateFormatter()
            created.locale = Locale(identifier: "en_US_POSIX")
            created.dateFormat = "MMM yyyy"
            return created
        }()

        func string(from date: Date) -> String {
            lock.lock()
            defer { lock.unlock() }
            return formatter.string(from: date)
        }
    }
    private static let monthFormatter = MonthFormatterBox()

    /// "Nov 2026"; a fixed locale so it reads the same everywhere.
    static func month(_ unixSeconds: Int64) -> String {
        monthFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(unixSeconds)))
    }

    /// The toolbar's line: "Scanned 2 min ago", or the scan under way.
    static func status(scanning: String?, scannedAt: Date?, cleanedAt: Date?, now: Date) -> String {
        if let scanning { return scanning.isEmpty ? "Scanning…" : Self.scanning(scanning) }
        if let cleanedAt, now.timeIntervalSince(cleanedAt) < 60 { return "Cleaned just now" }
        guard let scannedAt else { return "Not scanned yet" }
        let minutes = Int(now.timeIntervalSince(scannedAt) / 60)
        switch minutes {
        case ..<1: return "Scanned just now"
        case ..<60: return "Scanned \(minutes) min ago"
        case ..<(60 * 24): return "Scanned \(minutes / 60) h ago"
        default: return "Scanned \(minutes / (60 * 24)) d ago"
        }
    }
}

extension String {
    fileprivate var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
