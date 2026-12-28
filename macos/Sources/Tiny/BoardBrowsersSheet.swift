import Foundation
import TinyEngine

// What the board's Browsers sheet says (spec 2026-12-13-widget-board, track B; D90 to D96, D104 to D111, D202 to D206; renders "TinySift —
// Browsers Sheet", "— Extensions" and "— Open tabs"), from `BrowsersState`, its page model and the page's own words. Logic only: every
// figure is the page model's and every write stays `BrowsersState`'s and `BrowserTabsState`'s.
//
// Public API
//   BoardBrowsersSheet.make(browsers:page:now:saved:refusal:)   the header's caption, the card, and the footer with its Clean button
//   BoardBrowsersSheet.scanHeld(_:)          why Scan Again cannot act now
//   BoardBrowsersSheet.cleanHeld(...)        why a Clean (all, or one profile's) cannot start now
//   BoardBrowsersSheet.size(of:ticks:)       a profile row's size: what its ticked parts take, of what the card counts
//   BoardBrowsersSheet.parts(of:)            an open row's parts; `privacyNotes(of:)` the sentences after them
//   BoardBrowsersSheet.heldLine(...)         a running browser's line with the orange triangle (D204)
//   BoardBrowsersSheet.Result                the Clean segment's result line (D92, D202); `TabsResult` the Open tabs one (D203)
//   BoardBrowsersSheet.extensionGroups(_:)   the Extensions segment's groups

/// The sheet's segments (D96). Ticks exist only under Clean.
enum BoardBrowsersSegment: String, CaseIterable, Sendable {
    case clean, extensions, tabs

    var title: String {
        switch self {
        case .clean: "Clean"
        case .extensions: BrowsersCopy.extensionsTitle
        case .tabs: BrowsersCopy.tabsTitle
        }
    }
}

@MainActor struct BoardBrowsersSheet {
    static let title = BrowsersCopy.title

    /// `3 browsers · scanned 2 hours ago` (D106: the scope and the age, never the figure).
    let caption: String
    /// The card: what the scan found to clean, what it counts, the selection's legend and share of the bar.
    let figure: String
    let counts: String
    let legend: String
    let share: Double
    /// The footer: the selection's words, and the button, which names every part it takes.
    let footerWords: String
    let cleanTitle: String
    let cleanEnabled: Bool
    let cleanHelp: String

    static let nothingSelected = "Nothing selected"
    static let tickFirst = "Select what to clean first"
    static let waitForClean = "Wait for Clean to finish."
    /// Scan Again while an Undo that failed can be tried again (D202: the one Undo that holds a scan).
    static let retryHoldsScan = "Try Undo again first: a scan ends Undo."
    /// The result line, before a scan would end its Undo (D202).
    static let scanEndsUndo = "Scanning again ends Undo."
    /// Empty Trash's tooltip while Undo stands: core keeps a privacy clean's backup in the Trash.
    static let emptyTrashEndsUndo = "Emptying the Trash ends Undo: the backup of the cookies and history is in it."
    /// The result line after an Undo found its backup gone (core's `backup` refusal): trying again cannot help.
    static let undoGone = "Undo is no longer possible: its backup is missing."
    static let emptyTrashHelp = "Empty Trash. TinySift asks first."

    /// A Clean whose plan holds a running browser while an Undo stands: its quit is followed by a scan, which would end the Undo.
    static func undoHoldsQuit(_ browser: String, retry: Bool) -> String {
        "\(retry ? "Try Undo again" : "Scan Again") first: cleaning quits \(browser) and scans again, which ends Undo."
    }

    /// `saved` is the last finished scan kept across launches (what the tile shows): it dates a sheet that holds no list this session.
    /// `refusal` is why a running browser cannot be quit from here.
    static func make(browsers: BrowsersState, page: BrowsersPageModel, now: Date, saved: CleanLastScan? = nil,
                     accessAllowed: Bool = false, refusal: (BrowserIdentity) -> String?) -> BoardBrowsersSheet {
        let profiles = page.profiles
        let parts = profiles.flatMap { [$0.space.bytes, $0.offline.bytes].compactMap { $0 } }
        let found = parts.reduce(UInt64(0)) { $0.saturatingAdd($1.bytes) }
        let plan = page.plan
        let nothing = !profiles.contains { profile in BrowserPart.allCases.contains { profile.canTick($0) } }
        // What macOS keeps private is not known to be clean.
        let unread = profiles.contains(where: \.locked)
        let empty = unread ? BrowsersCopy.lockedWords(allowed: accessAllowed) : BrowsersCopy.nothingToClean
        let legend: String
        if plan.isEmpty {
            legend = nothing && !browsers.isScanning ? empty : nothingSelected
        } else if plan.bytes > 0 {
            legend = "\(BrowsersCopy.bytes(plan.bytes, floor: plan.isFloor)) selected"
        } else {
            legend = "\(BrowsersCopy.privacyParts(cookies: plan.cookies, history: plan.historyEntries).joined(separator: " · ")) selected"
        }
        let held = cleanHeld(browsers: browsers, page: page, profile: nil, refusal: refusal)
        let words: String
        if browsers.keepsList {
            words = CleanCopy.waitForScan
        } else if let held {
            words = held
        } else if plan.isEmpty {
            words = nothing && !browsers.isScanning ? empty : nothingSelected
        } else {
            let ticked = profiles.filter { !page.plan($0.key).isEmpty }.count
            words = "\(ticked) of \(profiles.count) \(noun(profiles.count)) selected"
        }
        let taken = browsers.isScanning ? nil : BrowsersCopy.cleanFigure(plan)
        let title: String
        if browsers.isWorking {
            title = browsers.cleanStartedFrom == nil ? "Cleaning…" : "Clean…"
        } else {
            title = taken.map { "Clean \($0)…" } ?? "Clean…"
        }
        let help: String
        if browsers.isWorking {
            help = "Cleaning"
        } else if browsers.isScanning {
            help = CleanCopy.waitForScan
        } else if plan.isEmpty {
            help = tickFirst
        } else {
            help = held ?? "Review what is cleaned before anything is"
        }
        return BoardBrowsersSheet(
            caption: caption(browsers: browsers, page: page, now: now, saved: saved),
            figure: BrowsersCopy.bytes(found, floor: unread || parts.contains(where: \.isFloor)),
            counts: "in \(profiles.count) \(noun(profiles.count))", legend: legend,
            share: found == 0 ? 0 : min(1, Double(plan.bytes) / Double(found)), footerWords: words, cleanTitle: title,
            cleanEnabled: !browsers.isScanning && !browsers.isWorking && !plan.isEmpty && held == nil, cleanHelp: help)
    }

    /// The card read as one sentence for VoiceOver.
    var spoken: String { "\(figure) \(counts), \(legend)" }

    private static func noun(_ profiles: Int) -> String { profiles == 1 ? "profile" : "profiles" }

    static func caption(browsers: BrowsersState, page: BrowsersPageModel, now: Date, saved: CleanLastScan? = nil) -> String {
        let count = page.groups.count
        let scope = count == 0 ? nil : "\(count) \(count == 1 ? "browser" : "browsers")"
        let age: String?
        let scanned = browsers.scannedAt.map { "scanned \(CleanLastScan.age(of: $0, at: now))" } ?? "scanned"
        switch browsers.phase {
        case .idle:
            age = saved.map { "scanned \(CleanLastScan.age(of: $0.finishedAt, at: now))" } ?? "not scanned yet"
        case .scanning: age = browsers.keepsList ? scanned : "scanning…"
        case .failed: age = browsers.showsEarlierList ? scanned : "scan failed"
        case .ready:
            // A scan that could read no browser has nothing to date (D332).
            age = browsers.isScanning && !browsers.keepsList ? "scanning…" : page.needsAccess ? nil : scanned
        }
        return [scope, age].compactMap { $0 }.joined(separator: " · ")
    }

    /// Why Scan Again cannot act now; nil when it can. A standing Undo never holds it (D202), except one that can be tried again.
    static func scanHeld(_ browsers: BrowsersState) -> String? {
        if browsers.isWorking { return waitForClean }
        if browsers.offersUndoRetry { return retryHoldsScan }
        return browsers.scanWaitsFor.map(RunningScan.waitFor)
    }

    /// Why the Clean of `profile` (nil: of every ticked part) cannot start now, beyond a scan, a Clean under way or nothing ticked;
    /// nil when it can. It is the page's own answer (`BrowsersState.cleanHeld`, then a running browser that cannot be quit from here),
    /// except that an Undo is not closed on a sheet (D104), so the line names Scan Again.
    static func cleanHeld(browsers: BrowsersState, page: BrowsersPageModel, profile: BrowserProfileKey?,
                          refusal: (BrowserIdentity) -> String?) -> String? {
        let plan = page.plan(profile)
        guard !browsers.isScanning, !browsers.isWorking, !plan.isEmpty else { return nil }
        if let browser = plan.quitFirst.first, browsers.undoStands { return undoHoldsQuit(browser.shortName, retry: browsers.offersUndoRetry) }
        return browsers.cleanHeld(profile) ?? plan.quitFirst.lazy.compactMap(refusal).first
    }

    // MARK: A profile's row and its parts

    /// What the row's ticked parts take of the profile's bytes: the whole figure where they take all of it, else `1.4 of 1.8 GB` (Space
    /// ticked, offline site data counted beside it and not taken; or the reverse; or nothing ticked: `0 MB of 1.8 GB`).
    static func size(of profile: BrowserProfileModel, ticks: BrowserTicks) -> String {
        guard !profile.locked else { return BrowsersCopy.unread }
        switch profile.space {
        case .scanning: return "Scanning…"
        case .unread: return BrowsersCopy.unread
        case .found(let space):
            let offline = profile.offline.bytes ?? BrowserBytes()
            let total = space.bytes.saturatingAdd(offline.bytes)
            let floor = space.isFloor || offline.isFloor
            var taken: UInt64 = 0
            var takenFloor = false
            if profile.canTick(.space), ticks.isTicked(.space, of: profile.key) {
                taken = taken.saturatingAdd(space.bytes)
                takenFloor = takenFloor || space.isFloor
            }
            if profile.canTick(.offline), ticks.isTicked(.offline, of: profile.key) {
                taken = taken.saturatingAdd(offline.bytes)
                takenFloor = takenFloor || offline.isFloor
            }
            guard taken != total else { return BrowsersCopy.bytes(total, floor: floor) }
            let part = BrowsersCopy.figure(taken, floor: takenFloor), whole = BrowsersCopy.figure(total, floor: floor)
            if part.unit == whole.unit { return "\(part.number) of \(whole.number) \(whole.unit)" }
            return "\(BrowsersCopy.bytes(taken, floor: takenFloor)) of \(BrowsersCopy.bytes(total, floor: floor))"
        }
    }

    /// The Cookies column: the cookies a Clean takes, not the profile's.
    static func cookies(of profile: BrowserProfileModel) -> String {
        profile.privacy.counts.map { BrowsersCopy.count($0.cookies) } ?? BrowsersCopy.unread
    }

    /// One part of an open row: its name, its figure on the right edge, the gray lines under it, and whether it shows a tick.
    struct Part: Equatable, Identifiable {
        let part: BrowserPart
        let title: String
        var figure: String?
        var lines: [String] = []
        let tickable: Bool
        var id: String { part.rawValue }
    }

    static func parts(of profile: BrowserProfileModel, accessAllowed: Bool = false) -> [Part] {
        var parts = [space(of: profile, accessAllowed: accessAllowed)]
        if let offline = profile.offline.bytes, offline.bytes > 0 {
            var lines = [BrowsersCopy.offlineNote]
            // A running browser's offline data has no tick and says why (D2).
            if profile.browser.isRunning { lines.append(BrowsersCopy.quitToClean(profile.browser.shortName)) }
            parts.append(Part(part: .offline, title: BrowsersCopy.offlineTitle, figure: BrowsersCopy.bytes(offline.bytes, floor: offline.isFloor),
                              lines: lines, tickable: profile.canTick(.offline)))
        }
        parts.append(privacy(of: profile, accessAllowed: accessAllowed))
        return parts
    }

    private static func space(of profile: BrowserProfileModel, accessAllowed: Bool) -> Part {
        var part = Part(part: .space, title: BrowsersCopy.spaceTitle, tickable: profile.canTick(.space))
        switch profile.space {
        case .scanning: part.lines = ["Scanning…"]
        case .unread:
            part.figure = BrowsersCopy.unread
            part.lines = [BrowsersCopy.rebuilds(profile.browser.shortName)]
        case .found(let bytes) where bytes.bytes == 0:
            part.lines = [profile.locked ? BrowsersCopy.lockedWords(allowed: accessAllowed) : BrowsersCopy.nothingToClean]
        case .found(let bytes):
            part.figure = BrowsersCopy.bytes(bytes.bytes, floor: bytes.isFloor)
            let kinds = BrowserSpaceKind.allCases.compactMap { kind -> String? in
                let size = bytes.byKind[kind] ?? 0
                return size > 0 ? "\(kind.name) \(BrowsersCopy.bytes(size))" : nil
            }
            if !kinds.isEmpty { part.lines = [kinds.joined(separator: " · ")] }
        }
        return part
    }

    private static func privacy(of profile: BrowserProfileModel, accessAllowed: Bool) -> Part {
        var part = Part(part: .privacy, title: BrowsersCopy.privacyTitle, tickable: profile.canTick(.privacy))
        switch profile.privacy {
        case .scanning: part.lines = ["Scanning…"]
        case .locked: part.lines = [BrowsersCopy.lockedWords(allowed: accessAllowed)]
        case .failed(let message): part.lines = [message]
        case .notSupported:
            part.lines = profile.browser.kind == .safari ? [BrowsersCopy.safariCookies, BrowsersCopy.safariHistory] : [BrowsersCopy.notSupported]
        case .counts(let counts) where counts.isEmpty:
            part.lines = ["\(BrowsersCopy.nothingToClean) · \(BrowsersCopy.count(counts.kept)) kept"]
        case .counts(let counts):
            part.figure = BrowsersCopy.privacyParts(cookies: counts.cookies, history: counts.history).joined(separator: " · ")
            part.lines = ["\(BrowsersCopy.trackers) \(BrowsersCopy.count(counts.trackers)) · \(BrowsersCopy.notUsed) \(BrowsersCopy.count(counts.old)) · \(BrowsersCopy.kept) \(BrowsersCopy.count(counts.kept))"]
        }
        return part
    }

    /// Privacy's sentences, a note after the parts: that the person stays signed in, and what history it takes.
    static func privacyNotes(of profile: BrowserProfileModel) -> [String] {
        guard let counts = profile.privacy.counts, !counts.isEmpty else { return [] }
        var notes: [String] = []
        if counts.cookies > 0 { notes.append(BrowsersCopy.staysSignedIn) }
        if counts.historyIsEmpty { notes.append(BrowsersCopy.noHistory) }
        if counts.history > 0 { notes.append("\(BrowsersCopy.historyOld) · \(BrowsersCopy.onThisMac)") }
        return notes
    }

    /// Why a profile row's tick cannot be pressed, when it is not a running scan or Clean.
    static func untickable(_ profile: BrowserProfileModel, accessAllowed: Bool = false) -> String? {
        if profile.locked { return BrowsersCopy.lockedWords(allowed: accessAllowed) }
        return profile.rowTickable ? nil : BrowsersCopy.nothingToClean
    }

    // MARK: A running browser's line (D204)

    struct HeldLine: Equatable {
        let text: String
        /// Nil where the browser cannot be quit from here: the line says why instead.
        let button: String?
        let enabled: Bool
        let help: String
    }

    /// `quitReason`: why Quit is off now (another action, a Clean, a copy it cannot name); `refusal`: the part of that which lasts;
    /// `undoHold`: the reason a standing Undo holds the Clean that would quit it (`undoHoldsQuit`), which replaces the promise that
    /// Clean quits it first.
    static func heldLine(_ browser: BrowserIdentity, cleanable: Bool, refusal: String?, quitReason: String?, quitting: Bool,
                         undoHold: String? = nil) -> HeldLine {
        let name = browser.shortName
        let open = "\(name) is open"
        if quitting { return HeldLine(text: "\(open) · Clean quits it first.", button: "Quitting…", enabled: false, help: "Quitting \(name)…") }
        if let refusal { return HeldLine(text: "\(open) · \(refusal)", button: nil, enabled: false, help: refusal) }
        let button = "Quit \(name)…"
        if let undoHold { return HeldLine(text: "\(open) · \(undoHold)", button: button, enabled: quitReason == nil, help: quitReason ?? button) }
        return HeldLine(text: cleanable ? "\(open) · Clean quits it first." : open, button: button, enabled: quitReason == nil,
                        help: quitReason ?? button)
    }

    // MARK: The result lines

    /// The Clean segment's result line (D92, D202): the run while it goes, with Stop; then the Clean's own notice with Undo, and Empty
    /// Trash where caches went to the Trash. A × only on a line with no Undo (D104).
    struct Result: Equatable {
        enum Action: Equatable {
            case stop(title: String, enabled: Bool, help: String?)
            case undo(title: String, enabled: Bool)
            case emptyTrash(enabled: Bool, endsUndo: Bool)
            case openAutomation
        }

        let mark: BoardToolMark
        let title: String
        let detail: String?
        let actions: [Action]
        let dismissable: Bool

        @MainActor static func of(_ browsers: BrowsersState, finderOff: Bool) -> Result? {
            if let run = browsers.runNotice {
                return Result(mark: .running, title: run.title, detail: nil,
                              actions: [.stop(title: run.stopTitle, enabled: run.canStop, help: run.stopHelp)], dismissable: false)
            }
            if browsers.cleaning {
                return Result(mark: .running, title: BoardRun.puttingBack.caption, detail: nil, actions: [], dismissable: false)
            }
            guard let notice = browsers.notice else { return nil }
            let free = !browsers.isWorking && !browsers.actions.isRunning
            // A backup that is gone ends the Undo: the line says so and offers none (D104: so it has its ×).
            let undoes = browsers.undoStands
            var actions: [Action] = []
            if undoes { actions.append(.undo(title: notice.retry ? "Try Undo again" : "Undo", enabled: free)) }
            if notice.trashed > 0 {
                actions.append(finderOff ? .openAutomation : .emptyTrash(enabled: free && !browsers.isScanning, endsUndo: undoes))
            }
            let lines: [String?] = notice.backupGone ? [undoGone]
                : [notice.detail, undoes && !notice.retry ? scanEndsUndo : nil, undoes && notice.trashed > 0 ? emptyTrashEndsUndo : nil]
            let detail = lines.compactMap { $0 }.joined(separator: "\n")
            return Result(mark: notice.mark == .ok ? .symbol("checkmark") : .warning, title: notice.title,
                          detail: detail.isEmpty ? nil : detail, actions: actions, dismissable: !undoes && !browsers.cleaning)
        }
    }

    /// The Open tabs segment's result line (D203): the last close, with Undo.
    struct TabsResult: Equatable {
        let mark: BoardToolMark
        let title: String
        let detail: String?
        let undoTitle: String
        let undoEnabled: Bool
        let undoHelp: String

        @MainActor static func of(_ tabs: BrowserTabsState) -> TabsResult? {
            guard let notice = tabs.notice else { return nil }
            return TabsResult(mark: notice.detail == nil ? .symbol("checkmark") : .warning, title: notice.title, detail: notice.detail,
                              undoTitle: tabs.reopening ? "Opening…" : "Undo", undoEnabled: !tabs.reopening && !tabs.actions.isRunning,
                              undoHelp: notice.undoHelp)
        }
    }

    // MARK: Extensions

    struct ExtensionGroup: Identifiable {
        let profile: BrowserProfileModel
        let title: String
        /// The group's one gray line, where it lists no extension.
        let note: String?
        let extensions: [FfiBrowserExtension]
        var id: BrowserProfileKey { profile.key }
    }

    /// One group per profile, flagged extensions first (the page model's order). Safari's live inside apps; Firefox's are not read.
    static func extensionGroups(_ page: BrowsersPageModel, accessAllowed: Bool = false) -> [ExtensionGroup] {
        page.profiles.compactMap { profile in
            let name = profile.browser.shortName
            let title = profile.solo ? name : "\(name) · \(profile.name)"
            switch profile.browser.kind {
            case .firefox: return nil
            case .safari: return ExtensionGroup(profile: profile, title: title, note: BrowsersCopy.safariExtensions, extensions: [])
            case .chrome, .arc, .brave, .edge, .vivaldi, .opera:
                return ExtensionGroup(profile: profile, title: title, note: !profile.extensions.isEmpty ? nil : profile.locked ? BrowsersCopy.lockedWords(allowed: accessAllowed) : BrowsersCopy.noExtensions,
                                      extensions: profile.extensions)
            }
        }
    }

    /// The browsers the Open tabs segment names: Opera has no tab list yet (B26).
    static func tabBrowsers(_ page: BrowsersPageModel) -> [BrowserIdentity] {
        page.groups.map(\.browser).filter { $0.kind.tabSupport != .none }
    }

    /// The header shows Scan Again (and owns ⌘R) once a scan has run or a list is kept; before then only the hub's Scan does.
    static func headerScans(_ browsers: BrowsersState) -> Bool { browsers.phase != .idle || browsers.report != nil }

    /// `Show 3 more · 1.2 MB`: the rest of a list behind its tenth row, with what it holds (D85, D108).
    static func moreTitle(hidden: [FfiBrowserExtension]) -> String {
        let size = hidden.reduce(UInt64(0)) { $0.saturatingAdd($1.sizeBytes) }
        return "Show \(hidden.count) more · \(BrowsersCopy.bytes(size))"
    }

    /// A list shows ten rows, then the rest behind its last line (D108).
    static let listLimit = 10
}
