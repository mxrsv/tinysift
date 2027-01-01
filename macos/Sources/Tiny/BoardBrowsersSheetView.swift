import AppKit
import SwiftUI
import TinyEngine

// The board's Browsers sheet (spec 2026-12-13-widget-board, track B; D90 to D96, D104 to D111, D202 to D206; renders "TinySift — Browsers
// Sheet", "— Extensions" and "— Open tabs"), drawn over the dimmed board on the shared tool-sheet blocks
// (`BoardToolSheet.swift`). `BoardBrowsersSheet` (logic) says what it shows. A Clean goes through `BrowsersState.requestClean` and its
// confirmation, a quit through `BrowsersQuit`, an extension opens in its browser, a tab closes through `BrowserTabsState`: the Browsers
// page's own calls. Opening the sheet scans nothing (D94).
//
// Public API
//   BoardBrowsersSheetView(browsers:...)   the header, the segments, each segment's list, the footer and the result lines
//   BoardBrowsersSheetHost(state:)         the sheet on the window's live state

struct BoardBrowsersSheetView: View {
    struct Actions {
        var close: () -> Void = {}
        /// Back to the sheet `steps` back in the trail (D154).
        var trailBack: (Int) -> Void = { _ in }
        /// A Clean: one profile's own, or of every ticked part (nil).
        var clean: (BrowserProfileKey?) -> Void = { _ in }
        var emptyTrash: () -> Void = {}
        var openAutomation: () -> Void = {}
        var reviewAccess: () -> Void = {}
        var openSafari: (String) -> Void = { _ in }
        var removeExtension: (FfiBrowserExtension, BrowserProfileModel) -> Void = { _, _ in }
        /// Chrome's own settings, where its AI model is turned off.
        var openAISettings: (BrowserIdentity) -> Void = { _ in }
        /// A running browser's Quit button, as `BrowsersQuit` answers for it.
        var quit: (BrowserIdentity) -> LookQuitLine.Quit? = { _ in nil }
        /// Why a running browser cannot be quit from here.
        var refusal: (BrowserIdentity) -> String? = { _ in nil }
    }

    let browsers: BrowsersState
    var now = Date()
    /// Finder Automation reads refused: Empty Trash gives way to its Settings button (R4).
    var finderOff = false
    /// The sheets this one was opened from (D154): the crumb under the header names them.
    var trail: [BoardCrumbStep] = []
    /// The last finished scan kept across launches (what the tile shows).
    var saved: CleanLastScan?
    /// macOS grants Full Disk Access now, whatever the list's scan met.
    var accessAllowed = false
    /// What an Empty Trash pressed here freed, while its line stands.
    var freed: BoardTrashFreedLine?
    /// The last list, kept across launches: shown while this session has none (`KeptList`).
    var kept: KeptList?
    var actions = Actions()
    @State private var segment: BoardBrowsersSegment
    /// The lists whose `N more` was opened, by their id.
    @State private var expanded: Set<String> = []
    /// When this sheet last started a scan (`systemUptime`): Scan Again turns into Stop in its slot, so the second click of a double-click
    /// must not stop it.
    @State private var startedAt: TimeInterval?
    @FocusState private var focus: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The widths of the profile rows' two figure columns, which the first group's line names.
    static let cookiesColumn: CGFloat = 60
    static let sizeColumn: CGFloat = 112

    init(browsers: BrowsersState, now: Date = Date(), finderOff: Bool = false, trail: [BoardCrumbStep] = [], saved: CleanLastScan? = nil,
         accessAllowed: Bool = false, freed: BoardTrashFreedLine? = nil, kept: KeptList? = nil, segment: BoardBrowsersSegment = .clean, actions: Actions = Actions()) {
        self.browsers = browsers
        self.now = now
        self.finderOff = finderOff
        self.trail = trail
        self.saved = saved
        self.accessAllowed = accessAllowed
        self.freed = freed
        self.kept = kept
        self.actions = actions
        _segment = State(initialValue: segment)
    }

    var body: some View {
        let page = browsers.keepsList ? browsers.settledPage : browsers.page
        let listed = !LookBrowsersChrome.of(hasReport: browsers.report != nil, hasBrowsers: !page.groups.isEmpty).hub
        let sheet = BoardBrowsersSheet.make(browsers: browsers, page: page, now: now, saved: saved, accessAllowed: accessAllowed, refusal: actions.refusal)
        let shownKept = listed || browsers.phase == .ready ? nil : kept
        let scanning = browsers.ownScanRunning || browsers.phase == .scanning
        // The first scan has the body to itself, its Stop included (D335); a list, or one kept from before, keeps the header's Stop.
        let scansInBody = ToolScanSwitch.isOn && browsers.phase == .scanning && !listed && shownKept == nil
        let banner = !listed && shownKept != nil && BoardKeptListView.hasBanner(scanning: scanning)
        VStack(alignment: .leading, spacing: 0) {
            BoardToolHeader(title: BoardBrowsersSheet.title, caption: banner ? LastScanLook.scope(of: sheet.caption) : sheet.caption, scanning: scanning, stopsInBody: scansInBody,
                            offersScan: !banner && (BoardBrowsersSheet.headerScans(browsers) || shownKept != nil), scanLeads: shownKept != nil,
                            scanHeld: BoardBrowsersSheet.scanHeld(browsers), scanAgain: scan, stop: stopClicked, close: actions.close, trail: trail, trailBack: actions.trailBack) {}
            if listed {
                segments
                if segment != .tabs, let rescan = browsers.rescan { BoardToolRescan(rescan: rescan) }
                switch segment {
                case .clean: cleanSegment(page, sheet)
                case .extensions: extensionsSegment(page).boardKept(browsers.keepsList)
                case .tabs: tabsSegment(page)
                }
            } else if let shownKept {
                // Its rows are profiles, not files: nothing on disk is looked at.
                BoardKeptListView(list: shownKept, scanning: scanning, held: BoardBrowsersSheet.scanHeld(browsers), problem: problem, picture: .none, now: now, scan: scan)
            } else {
                BoardSheetCentred {
                    if scansInBody { BoardToolScanView(scan: .browsers(browsers), stop: stopClicked) } else { hub }
                }
            }
        }
        .animation(reduceMotion ? nil : Theme.Motion.base, value: browsers.detail)
    }

    private var segments: some View {
        LookSegmented(items: BoardBrowsersSegment.allCases.map { LookSegmented<BoardBrowsersSegment>.Item(id: $0, title: $0.title) },
                      picked: segment, label: "Browsers sections", compact: true) { segment = $0 }
            .fixedSize()
            .padding(.horizontal, BoardLayout.sheetInset)
            .padding(.bottom, Theme.Space.s3)
    }

    // MARK: Scan

    private var problem: String? { if case .failed(let message) = browsers.phase { message } else { nil } }

    /// Starts a scan, noting when, for the double-click guard on Stop. It ends a standing Undo (D202) and the line of
    /// what an Empty Trash freed, which a scan the sheet starts by itself after a quit leaves standing.
    private func scan() {
        guard browsers.scan(endingUndo: true) != nil else { return }
        startedAt = ProcessInfo.processInfo.systemUptime
        freed?.dismiss()
    }

    private func stopClicked() {
        let since = startedAt.map { ProcessInfo.processInfo.systemUptime - $0 }
        guard LookLargeFilesHubModel.takesStopClick(sinceStart: since, interval: NSEvent.doubleClickInterval) else { return }
        browsers.cancel()
    }

    /// Never scanned (what it looks at, read-only, with Scan: D94), scanning with the browser core reads, no browsers and a failed scan,
    /// in the words of the page's hub.
    private var hub: some View {
        let held = BoardBrowsersSheet.scanHeld(browsers)
        let model = LookBrowsersHubModel.of(browsers, held: held)
        return BoardToolMessage(title: model.title, text: model.sentence,
                                count: model.figure.flatMap { $0.shown ? ($0.value, $0.label) : nil },
                                spinning: browsers.phase == .scanning && model.figure?.shown != true,
                                quiet: browsers.phase == .idle ? LookLargeFilesHubModel.readOnly : nil,
                                held: model.actions.contains { $0 != .stop } ? held : nil) {
            ForEach(model.actions.filter { $0 != .stop }, id: \.self) { action in
                // ⌘R is the header's Scan Again once it shows; this button takes it only before then.
                if BoardBrowsersSheet.headerScans(browsers) {
                    BoardActionButton(title: action == .start ? "Scan" : action.title, action: scan)
                        .disabled(!model.enabled(action)).help(held ?? "")
                } else {
                    BoardActionButton(title: action == .start ? "Scan" : action.title, action: scan)
                        .keyboardShortcut("r", modifiers: .command)
                        .disabled(!model.enabled(action)).help(held ?? "")
                }
            }
        }
    }

    // MARK: Clean

    @ViewBuilder private func cleanSegment(_ page: BrowsersPageModel, _ sheet: BoardBrowsersSheet) -> some View {
        // The run's line with its Stop and Undo and a failed scan stay in view; the other warnings and the summary scroll away with the
        // profiles (D267).
        let result = BoardBrowsersSheet.Result.of(browsers, finderOff: finderOff)
        // At the foot of the summary card (D361), which then stays in view too; under the header while the card is dimmed or not shown.
        let results = freed == nil && result == nil ? nil : AnyView(VStack(spacing: 0) { resultLines(result) })
        let inCard = results != nil && !browsers.keepsList && !page.needsAccess
        if inCard { summary(sheet, results: results) } else { resultLines(result) }
        if let message = browsers.scanFailure {
            BoardToolNotice(text: "\(BrowsersCopy.scanFailed). \(message)") {}
        }
        if page.needsAccess {
            BoardSheetCentred { accessNeeded(page) }.boardKept(browsers.keepsList)
        } else {
            profileList(page, sheet, summaryPinned: inCard)
        }
    }

    /// macOS let the scan read no browser (D332): why and the one button, in place of a list of rows that say it one by one.
    /// Once macOS grants the access the list is still the old scan's: the button then scans.
    @ViewBuilder private func accessNeeded(_ page: BrowsersPageModel) -> some View {
        if accessAllowed {
            let held = BoardBrowsersSheet.scanHeld(browsers)
            BoardToolMessage(title: BrowsersCopy.accessAllowedTitle, text: BrowsersCopy.accessAllowedDetail, held: held) {
                BoardActionButton(title: LookLargeFilesHubModel.Action.scanAgain.title, action: scan).disabled(held != nil || browsers.isScanning)
            }
        } else {
            accessMessage(page)
        }
    }

    private func accessMessage(_ page: BrowsersPageModel) -> some View {
        BoardToolMessage(title: BrowsersCopy.accessTitle, text: BrowsersCopy.accessDetail(page.groups.map(\.browser.shortName))) {
            BoardActionButton(title: PermissionCopy.allowFullDisk, action: actions.reviewAccess)
        }
    }

    @ViewBuilder private func profileList(_ page: BrowsersPageModel, _ sheet: BoardBrowsersSheet, summaryPinned: Bool) -> some View {
        let ids = page.profiles.map { Self.rowID($0.key) }
        BoardToolList(ids: ids, rows: ids.count + page.groups.count, focus: $focus, path: Self.noPath,
                      openRow: .some(browsers.detail.map(Self.rowID)),
                      above: AnyView(VStack(alignment: .leading, spacing: 0) {
                          aboveProfiles(page)
                          if !summaryPinned { summary(sheet, results: nil) }
                      })) {
            ForEach(Array(page.groups.enumerated()), id: \.element.id) { index, group in
                VStack(alignment: .leading, spacing: 0) {
                    groupLine(group.browser, title: group.browser.shortName, columns: index == 0)
                    BoardRows(group.profiles, closes: group.aiModelBytes == 0) { profile in row(profile, page: page) }
                    if group.aiModelBytes > 0 { aiModelRow(group).environment(\.boardRowEnds, BoardRowEnds(top: group.profiles.isEmpty)) }
                }
                .padding(.bottom, Theme.Space.s2)
            }
        }
        .boardKept(browsers.keepsList)
        BoardToolFooter(words: sheet.footerWords, actionTitle: sheet.cleanTitle, enabled: sheet.cleanEnabled, help: sheet.cleanHelp,
                        nothingSelected: sheet.footerWords == BoardBrowsersSheet.nothingSelected, action: { actions.clean(nil) }, accessories: { EmptyView() })
    }

    /// The private profiles, then a line for each open browser.
    @ViewBuilder private func aboveProfiles(_ page: BrowsersPageModel) -> some View {
        // A profile macOS keeps private says so on its row; the way to allow it is also here, where it shows without opening a row.
        let locked = page.profiles.filter(\.locked).count
        if locked > 0, accessAllowed {
            let held = BoardBrowsersSheet.scanHeld(browsers)
            BoardToolNotice(text: "\(BrowsersCopy.accessAllowedTitle). \(BrowsersCopy.accessAllowedDetail)") {
                BoardSheetButton(title: LookLargeFilesHubModel.Action.scanAgain.title, action: scan).disabled(held != nil || browsers.isScanning).help(held ?? "")
            }
        } else if locked > 0 {
            BoardToolNotice(text: "\(BrowsersCopy.accessTitle) for \(locked == 1 ? "1 profile" : "\(locked) profiles"). \(BrowsersCopy.accessDetail)") {
                BoardSheetButton(title: BrowsersCopy.accessAction, action: actions.reviewAccess)
            }
        }
        ForEach(page.groups.filter(\.browser.isRunning)) { group in heldLine(group) }
    }

    private func summary(_ sheet: BoardBrowsersSheet, results: AnyView?) -> some View {
        BoardToolSummary(figure: sheet.figure, counts: sheet.counts, legend: sheet.legend, share: sheet.share, spoken: sheet.spoken,
                         results: results)
            .padding(.horizontal, BoardLayout.sheetInset)
            .padding(.bottom, Theme.Space.s3)
    }

    /// No row of this sheet is a file Quick Look could show.
    private static func noPath(_: String) -> String? { nil }

    @ViewBuilder private func resultLines(_ result: BoardBrowsersSheet.Result?) -> some View {
        if let freed { freed }
        if let result { resultLine(result) }
    }

    private func resultLine(_ result: BoardBrowsersSheet.Result) -> some View {
        BoardToolResult(mark: result.mark, title: result.title, detail: result.detail, actions: result.actions.map { action in
            switch action {
            case .stop(let title, let enabled, let help): BoardToolResult.Action(title: title, enabled: enabled, help: help) { browsers.stopClean() }
            case .undo(let title, let enabled): BoardToolResult.Action(title: title, enabled: enabled) { browsers.undo() }
            case .emptyTrash(let enabled, let endsUndo):
                BoardToolResult.Action(title: "Empty Trash…", enabled: enabled,
                                       help: endsUndo ? BoardBrowsersSheet.emptyTrashEndsUndo : BoardBrowsersSheet.emptyTrashHelp, run: actions.emptyTrash)
            case .openAutomation: BoardToolResult.Action(title: PermissionCopy.openAutomationSettings, run: actions.openAutomation)
            }
        }, dismiss: result.dismissable ? { browsers.dismissNotice() } : nil)
    }

    /// A running browser's line (D204): the orange triangle, what Clean does, and Quit.
    private func heldLine(_ group: BrowserGroupModel) -> some View {
        let quit = actions.quit(group.browser)
        let held = browsers.undoStands && browsers.page.plan.quitFirst.contains { $0.kind == group.browser.kind }
        let line = BoardBrowsersSheet.heldLine(group.browser, cleanable: group.profiles.contains(where: \.rowTickable),
                                               refusal: actions.refusal(group.browser), quitReason: quit?.reason, quitting: quit?.quitting == true,
                                               undoHold: held ? BoardBrowsersSheet.undoHoldsQuit(group.browser.shortName, retry: browsers.offersUndoRetry) : nil)
        return BoardToolNotice(text: line.text) {
            if let title = line.button, let quit {
                BoardSheetButton(title: title, action: quit.action).disabled(!line.enabled).help(line.help)
            }
        }
    }

    /// A group's line: the browser's own icon and name, and over the first group the names of the two figure columns.
    private func groupLine(_ browser: BrowserIdentity, title: String, note: String? = nil, columns: Bool = false) -> some View {
        HStack(spacing: BoardLayout.sheetRowSpace) {
            // The icon in the ticks' column, then the rows' gap, so the name starts where a row's picture does.
            HStack(spacing: BoardLayout.sheetRowSpace) {
                Image(nsImage: BrowserPictures.icon(browser.bundleID)).resizable().interpolation(.high).scaledToFit()
                    .frame(width: BoardLayout.sheetGroupIcon, height: BoardLayout.sheetGroupIcon).accessibilityHidden(true)
                Text(verbatim: title).font(.scaled(.body, .title)).foregroundStyle(Theme.Look.Board.value)
                    .lineLimit(1).truncationMode(.middle).mayCutOff()
                if let note {
                    Text(verbatim: note).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).numerals().lineLimit(1).fixedSize()
                }
            }
            Spacer(minLength: Theme.Space.s3)
            if columns {
                Group {
                    Text("Cookies").frame(width: Self.cookiesColumn, alignment: .trailing)
                    Text("Size").frame(width: Self.sizeColumn, alignment: .trailing)
                    Color.clear.frame(width: BoardLayout.rowButton, height: 1)
                }
                .font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
                .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .frame(minHeight: BoardLayout.sheetItemMore)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    static func rowID(_ key: BrowserProfileKey) -> String { "profile-\(key.kind.order)-\(key.profileID)" }

    private func row(_ profile: BrowserProfileModel, page: BrowsersPageModel) -> some View {
        let open = browsers.detail == profile.key
        let name = profile.solo ? profile.browser.shortName : profile.name
        let mark: SmartCleanCard.Mark = profile.rowTickable ? browsers.rowMark(of: profile) : .off
        let busy = browsers.isScanning || browsers.isWorking
        let untickable = BoardBrowsersSheet.untickable(profile, accessAllowed: accessAllowed)
        let tick = BoardToolTick(mark: mark, label: "\(mark == .off ? "Include" : "Leave out") \(name)", locked: busy || untickable != nil,
                                 lockedReason: busy ? nil : untickable) { browsers.toggleRow(profile.key) }
        return BoardToolRow(id: Self.rowID(profile.key), name: name,
                            reason: profile.locked ? BrowsersCopy.lockedWords(allowed: accessAllowed) : profile.account ?? BrowsersCopy.notSignedIn,
                            reasonWarns: profile.locked, size: BoardBrowsersSheet.size(of: profile, ticks: browsers.ticks), sizeWidth: Self.sizeColumn,
                            column: (BoardBrowsersSheet.cookies(of: profile), Self.cookiesColumn), sizeQuiet: page.plan(profile.key).isEmpty, tick: tick, open: open,
                            pictureWidth: 0, detailsInset: BoardLayout.sheetRowInset + BoardLayout.sheetTick + BoardLayout.sheetRowSpace, focus: $focus,
                            disclose: { if open { browsers.closeDetail() } else { browsers.openDetail(profile.key) } },
                            picture: { EmptyView() }, hover: { EmptyView() },
                            details: { details(profile, page: page) })
    }

    /// Chrome's on-device AI model, after its profiles: its size and the way to Chrome's own switch. It has no tick, and the sheet's
    /// figures leave it out (`BrowserGroupModel.aiModelBytes`).
    private func aiModelRow(_ group: BrowserGroupModel) -> some View {
        // Opening Chrome during a Clean, this sheet's or another's, would hold back the caches that Clean is taking.
        let held = browsers.isWorking ? BoardBrowsersSheet.waitForClean : browsers.writeElsewhere().map(RunningScan.waitFor)
        return HStack(spacing: BoardLayout.sheetRowSpace) {
            BoardRowSentence(name: BrowsersCopy.aiModelTitle, sentence: BrowsersCopy.aiModelDetail, weight: .text)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: BrowsersCopy.bytes(group.aiModelBytes)).font(Theme.number(.body)).foregroundStyle(Theme.Look.Board.caption)
                .lineLimit(1).fixedSize()
            BoardRowButton(title: BrowsersCopy.aiModelAction) { actions.openAISettings(group.browser) }
                .disabled(held != nil).opacity(held == nil ? 1 : Theme.Look.Board.dimmed)
                .help(held ?? BrowsersCopy.aiModelAction)
        }
        // The name starts where a profile's does, after the room of its tick.
        .padding(.leading, BoardLayout.sheetTick + BoardLayout.sheetRowSpace)
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .padding(.vertical, Theme.Space.s1)
        .frame(minHeight: BoardLayout.sheetRow)
        .boardRowFace()
        .accessibilityElement(children: .contain)
    }

    /// An open row (D91): the profile's three parts, each with its own tick where it can be taken, Privacy's sentences after them, and
    /// this profile's own Clean (B28).
    private func details(_ profile: BrowserProfileModel, page: BrowsersPageModel) -> some View {
        let notes = BoardBrowsersSheet.privacyNotes(of: profile)
        let plan = page.plan(profile.key)
        let held = BoardBrowsersSheet.cleanHeld(browsers: browsers, page: page, profile: profile.key, refusal: actions.refusal)
        let off = browsers.isScanning || browsers.isWorking || plan.isEmpty || held != nil
        let help = browsers.isWorking ? "Cleaning" : browsers.isScanning ? CleanCopy.waitForScan : plan.isEmpty ? BoardBrowsersSheet.tickFirst : held ?? ""
        return VStack(alignment: .leading, spacing: Theme.Space.s2) {
            ForEach(BoardBrowsersSheet.parts(of: profile, accessAllowed: accessAllowed)) { part in partLine(part, of: profile) }
            if !notes.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(notes, id: \.self) { note in caption(note) }
                }
                .padding(.leading, BoardLayout.sheetTick + BoardLayout.sheetRowSpace)
            }
            HStack(spacing: Theme.Space.s2) {
                if profile.locked, !accessAllowed {
                    BoardRowButton(title: BrowsersCopy.accessAction, action: actions.reviewAccess).help(BrowsersCopy.accessDetail)
                }
                if profile.browser.kind == .safari, !profile.locked {
                    BoardRowButton(title: "Open Safari") { actions.openSafari(profile.browser.bundleID) }
                }
                BoardRowButton(title: browsers.isWorking && browsers.cleanStartedFrom == profile.key ? "Cleaning…" : "Clean Profile…") {
                    actions.clean(profile.key)
                }
                .disabled(off).opacity(off ? Theme.Look.Board.dimmed : 1).help(help)
            }
            .padding(.leading, BoardLayout.sheetTick + BoardLayout.sheetRowSpace)
            .padding(.top, Theme.Space.s1)
        }
    }

    private func partLine(_ part: BoardBrowsersSheet.Part, of profile: BrowserProfileModel) -> some View {
        let ticked = browsers.isTicked(part.part, of: profile)
        return HStack(alignment: .top, spacing: BoardLayout.sheetRowSpace) {
            if part.tickable {
                BoardToolTickView(tick: BoardToolTick(mark: ticked ? .on : .off, label: part.title,
                                                      locked: browsers.isScanning || browsers.isWorking) { browsers.toggle(part.part, of: profile.key) })
            } else {
                Color.clear.frame(width: BoardLayout.sheetTick, height: 1)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(part.title).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value)
                ForEach(part.lines, id: \.self) { line in caption(line) }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: Theme.Space.s3)
            if let figure = part.figure {
                Text(verbatim: figure).font(.scaled(.body, .value)).numerals().multilineTextAlignment(.trailing)
                    .foregroundStyle(ticked ? Theme.Look.Board.value : Theme.Look.Board.caption)
                    .fixedSize(horizontal: false, vertical: true)
                    // The row's chevron column, so the figure ends where the row's size does.
                    .padding(.trailing, BoardLayout.rowButton + BoardLayout.sheetRowSpace)
            }
        }
    }

    private func caption(_ text: String) -> some View {
        Text(verbatim: text).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Extensions

    private func extensionsSegment(_ page: BrowsersPageModel) -> some View {
        let groups = BoardBrowsersSheet.extensionGroups(page, accessAllowed: accessAllowed)
        let limit = BoardBrowsersSheet.listLimit
        let shown: (BoardBrowsersSheet.ExtensionGroup) -> [FfiBrowserExtension] = { group in
            expanded.contains(Self.rowID(group.id)) ? group.extensions : Array(group.extensions.prefix(limit))
        }
        let ids = groups.flatMap { group in shown(group).map { Self.extensionID($0, in: group.profile) } }
        return BoardToolList(ids: ids, rows: ids.count + groups.count, focus: $focus, path: Self.noPath) {
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: 0) {
                    groupLine(group.profile.browser, title: group.title)
                    if let note = group.note { quietLine(note) }
                    BoardRows(shown(group), id: \.id) { item in extensionRow(item, in: group.profile) }
                    let open = expanded.contains(Self.rowID(group.id))
                    if group.extensions.count > limit {
                        moreLine(open ? BrowsersCopy.fewer : BoardBrowsersSheet.moreTitle(hidden: Array(group.extensions.dropFirst(limit))), open: open) {
                            if open { expanded.remove(Self.rowID(group.id)) } else { expanded.insert(Self.rowID(group.id)) }
                        }
                    }
                }
                .padding(.bottom, Theme.Space.s2)
            }
        }
    }

    private static func extensionID(_ item: FfiBrowserExtension, in profile: BrowserProfileModel) -> String {
        "extension-\(rowID(profile.key))-\(item.id)"
    }

    private func extensionRow(_ item: FfiBrowserExtension, in profile: BrowserProfileModel) -> some View {
        let browser = profile.browser.shortName
        let flag = BrowsersCopy.extensionFlag(item)
        return BoardBrowsersItemRow(
            id: Self.extensionID(item, in: profile), name: item.name, caption: flag.isEmpty ? nil : flag, warns: item.stale && !item.disabled,
            figure: BrowsersCopy.bytes(item.sizeBytes), focus: $focus,
            control: .init(title: BrowsersCopy.removeIn(browser), icon: BrowserPictures.icon(profile.browser.bundleID),
                           label: "Remove \(item.name) in \(browser)", help: "\(BrowsersCopy.removeIn(browser)). \(BrowsersCopy.removeHelp(browser))",
                           enabled: BrowserExtensionPage.url(for: item.id) != nil, width: BoardLayout.sheetExtensionControl) {
                actions.removeExtension(item, profile)
            }) {
            if let image = BrowserPictures.picture(item.iconPath) {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
            } else {
                Image(systemName: "puzzlepiece.extension.fill").font(.icon(.medium)).foregroundStyle(Theme.Look.Board.label)
            }
        }
    }

    // MARK: Open tabs

    @ViewBuilder private func tabsSegment(_ page: BrowsersPageModel) -> some View {
        let tabs = browsers.tabs
        if let result = BoardBrowsersSheet.TabsResult.of(tabs) {
            BoardToolResult(mark: result.mark, title: result.title, detail: result.detail,
                            actions: [BoardToolResult.Action(title: result.undoTitle, enabled: result.undoEnabled, help: result.undoHelp) { tabs.undo() }])
        }
        let list = BoardBrowsersSheet.tabBrowsers(page)
        let ids = list.flatMap { browser in shownTabs(browser).map { Self.tabID($0, in: browser) } }
        BoardToolList(ids: ids, rows: ids.count + list.count, focus: $focus, path: Self.noPath) {
            ForEach(list, id: \.kind) { browser in
                VStack(alignment: .leading, spacing: 0) {
                    groupLine(browser, title: browser.shortName, note: tabsCount(browser))
                    tabsContent(browser)
                }
                .padding(.bottom, Theme.Space.s2)
                // Reading what macOS would answer asks nothing; the list follows only when it already allows it (B22).
                .task(id: browser.isRunning) {
                    if browser.isRunning { await tabs.open(Self.target(browser))?.value }
                }
            }
        }
        // Back from System Settings: look again, still without asking.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            for browser in list where browser.isRunning {
                switch tabs.phase(browser.kind) {
                case .denied?, .needsAccess?, .notRunning?: tabs.open(Self.target(browser))
                default: break
                }
            }
        }
    }

    private static func target(_ browser: BrowserIdentity) -> BrowserTabsTarget {
        BrowserTabsTarget(kind: browser.kind, bundleID: browser.bundleID, name: browser.shortName)
    }

    private static func tabID(_ tab: BrowserTab, in browser: BrowserIdentity) -> String { "tab-\(browser.kind.order)-\(tab.address)" }

    private static func tabsID(_ browser: BrowserIdentity) -> String { "tabs-\(browser.kind.order)" }

    private func loadedTabs(_ browser: BrowserIdentity) -> [BrowserTab]? {
        guard browser.isRunning, case .loaded(let list)? = browsers.tabs.phase(browser.kind) else { return nil }
        return list
    }

    private func shownTabs(_ browser: BrowserIdentity) -> [BrowserTab] {
        let list = loadedTabs(browser) ?? []
        return expanded.contains(Self.tabsID(browser)) ? list : Array(list.prefix(BoardBrowsersSheet.listLimit))
    }

    private func tabsCount(_ browser: BrowserIdentity) -> String? {
        loadedTabs(browser).map { BrowsersCopy.tabsCount($0.count, in: browser.shortName) }
    }

    @ViewBuilder private func tabsContent(_ browser: BrowserIdentity) -> some View {
        let tabs = browsers.tabs
        let name = browser.shortName
        if browser.kind.tabSupport == .firefox {
            quietLine(BrowsersCopy.firefoxTabs)
        } else if !browser.isRunning {
            quietLine(BrowsersCopy.notOpen(name))
        } else {
            switch tabs.phase(browser.kind) {
            case nil, .checking?, .loading?:
                ProgressView().controlSize(.mini).accessibilityLabel(BrowsersCopy.readingTabs)
                    .padding(.horizontal, BoardLayout.sheetRowInset)
                    .frame(maxWidth: .infinity, minHeight: BoardLayout.rowButton, alignment: .leading)
            case .needsAccess?, .asking?:
                gate(title: BrowsersCopy.allowTitle(name), detail: BrowsersCopy.allowDetail, action: BrowsersCopy.allowAction,
                     pending: tabs.phase(browser.kind) == .asking) { tabs.allow(Self.target(browser)) }
            case .denied?:
                gate(title: BrowsersCopy.deniedTitle(name), detail: BrowsersCopy.deniedDetail(name), action: BrowsersCopy.accessAction,
                     pending: false, perform: actions.openAutomation)
            case .notRunning?:
                quietLine(BrowsersCopy.notOpen(name))
            case .failed(let message)?:
                problem(message, action: BrowsersCopy.tryAgain) { tabs.open(Self.target(browser)) }
            case .loaded(let list)?:
                if list.isEmpty { quietLine(BrowsersCopy.noTabs) }
                BoardRows(shownTabs(browser)) { tab in tabRow(tab, in: browser) }
                if list.count > BoardBrowsersSheet.listLimit {
                    let open = expanded.contains(Self.tabsID(browser))
                    moreLine(open ? BrowsersCopy.fewer : BrowsersCopy.moreTabs(list.count - BoardBrowsersSheet.listLimit), open: open) {
                        if open { expanded.remove(Self.tabsID(browser)) } else { expanded.insert(Self.tabsID(browser)) }
                    }
                }
                if let line = tabs.problems[browser.kind] {
                    problem(line.text, action: line.refresh ? BrowsersCopy.refresh : nil) { tabs.open(Self.target(browser)) }
                }
            }
        }
    }

    private func tabRow(_ tab: BrowserTab, in browser: BrowserIdentity) -> some View {
        let tabs = browsers.tabs
        let enabled = tabs.canClose(browser.kind)
        // A stand-in for the site's icon: TinySift reads no favicon (D205).
        return BoardBrowsersItemRow(
            id: Self.tabID(tab, in: browser), name: tab.name, caption: tab.host, focus: $focus,
            control: .init(symbol: "xmark", label: BrowsersCopy.closeLabel(tab.name), help: enabled ? BrowsersCopy.closeTab : CleanCopy.waitForAction,
                           enabled: enabled, working: tabs.closing.contains(tab.address), width: BoardLayout.rowButton) {
                tabs.close(tab, in: Self.target(browser), replacing: true)
            }) {
            Image(systemName: "globe").font(.icon(.medium)).foregroundStyle(Theme.Look.Board.caption)
        }
    }

    // MARK: Lines

    /// A gray line with no fill: a group that lists nothing says why.
    private func quietLine(_ text: String) -> some View {
        caption(text)
            .padding(.horizontal, BoardLayout.sheetRowInset)
            .frame(maxWidth: .infinity, minHeight: BoardLayout.rowButton, alignment: .leading)
    }

    /// The row that asks for Automation or points to Settings, at the list's row height.
    private func gate(title: String, detail: String, action: String, pending: Bool, perform: @escaping () -> Void) -> some View {
        HStack(spacing: BoardLayout.sheetRowSpace) {
            BoardRowSentence(name: title, sentence: detail, weight: .text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            ZStack {
                // The button keeps its place while macOS asks, so nothing beside it moves.
                BoardRowButton(title: action, action: perform).opacity(pending ? 0 : 1).disabled(pending)
                if pending { ProgressView().controlSize(.small).accessibilityLabel("Waiting for macOS") }
            }
        }
        .padding(.horizontal, BoardLayout.sheetRowInset).padding(.vertical, Theme.Space.s1)
        .frame(minHeight: BoardLayout.sheetRow)
        .boardRowFace()
    }

    private func problem(_ text: String, action: String?, perform: @escaping () -> Void) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
            Image(systemName: Severity.warning.symbol).font(.icon(.micro)).foregroundStyle(Theme.Look.Board.warning).accessibilityHidden(true)
            Text(verbatim: text).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Theme.Space.s2)
            if let action { BoardRowButton(title: action, action: perform) }
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .frame(minHeight: BoardLayout.sheetItemMore)
    }

    /// `9 more` and `Show fewer` in white with a chevron, never System Blue (D85).
    private func moreLine(_ title: String, open: Bool = false, action: @escaping () -> Void) -> some View {
        HStack(spacing: Theme.Space.s1) {
            Text(title).font(.scaled(.body, .value)).numerals()
            Image(systemName: open ? "chevron.up" : "chevron.down").font(.icon(.micro, .value)).accessibilityHidden(true)
        }
        .foregroundStyle(Theme.Look.Board.value)
        .padding(.vertical, Theme.Space.s1 / 2).padding(.horizontal, Theme.Space.s1)
        .contentShape(Rectangle())
        .statsActivatable(cornerRadius: Theme.Radius.small, action: action)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isButton)
        .padding(.leading, BoardLayout.sheetRowInset - Theme.Space.s1)
        .frame(minHeight: BoardLayout.sheetItemMore, alignment: .leading)
    }
}

/// One row of the Extensions and Open tabs lists (D96: no tick): an 18 pt picture, the name with its gray words after it, a figure where the list
/// has one, and the row's one control in a slot of a fixed width, so figures end on one edge. The control shows on hover and on
/// keyboard focus and is the row's accessibility action.
struct BoardBrowsersItemRow<Picture: View>: View {
    struct Control {
        var title: String?
        var icon: NSImage?
        var symbol: String?
        let label: String
        let help: String
        var enabled = true
        /// The control's call is under way: a spinner holds its place.
        var working = false
        let width: CGFloat
        let run: () -> Void
    }

    let id: String
    let name: String
    var caption: String?
    /// The caption carries a white triangle (an extension not updated in a year).
    var warns = false
    var figure: String?
    var focus: FocusState<String?>.Binding
    let control: Control
    @ViewBuilder var picture: () -> Picture
    @State private var hovering = false
    @State private var focused = false

    var body: some View {
        HStack(spacing: BoardLayout.sheetRowSpace) {
            HStack(spacing: BoardLayout.sheetRowSpace) {
                picture().frame(width: BoardLayout.sheetPicture, height: BoardLayout.sheetPicture).accessibilityHidden(true)
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                    Text(verbatim: name).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value)
                        .lineLimit(1).truncationMode(.middle).mayCutOff()
                    if let caption {
                        HStack(spacing: Theme.Space.s1) {
                            if warns {
                                Image(systemName: Severity.warning.symbol).font(.icon(.micro)).foregroundStyle(Theme.Look.Board.value)
                                    .accessibilityHidden(true)
                            }
                            Text(verbatim: caption).lineLimit(1).truncationMode(.middle).mayCutOff()
                        }
                        .font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption)
                        // Why the row carries a triangle is read before the end of a long name.
                        .layoutPriority(warns ? 1 : 0)
                    }
                }
                Spacer(minLength: Theme.Space.s2)
                if let figure {
                    Text(verbatim: figure).font(Theme.number(.body)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1).fixedSize()
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([name, caption, figure].compactMap { $0 }.joined(separator: ", "))
            .accessibilityActions {
                if control.enabled, !control.working { Button(control.label, action: control.run) }
            }
            slot.frame(width: control.width, alignment: .trailing)
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .frame(minHeight: BoardLayout.sheetRow)
        .boardRowFace(hovering ? Theme.Look.Board.rowHover : Theme.Look.Board.row)
        .onHover { hovering = $0 }
        .help(name)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var slot: some View {
        if control.working {
            ProgressView().controlSize(.small).accessibilityLabel("Closing")
        } else {
            face
                .opacity(control.enabled ? 1 : Theme.Look.Board.dimmed)
                .statsActivatable(cornerRadius: BoardLayout.rowButton / 2, focusTint: Theme.Look.Board.buttonHover, focus: focus, id: id,
                                  focusShown: { focused = $0 }) { if control.enabled { control.run() } }
                // Drawn only on hover and keyboard focus; still there for Tab to reach.
                .opacity(hovering || focused ? 1 : 0)
                .help(control.help)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(control.label)
                .accessibilityAddTraits(.isButton)
        }
    }

    private var face: some View {
        HStack(spacing: Theme.Space.s1) {
            if let icon = control.icon {
                Image(nsImage: icon).resizable().interpolation(.high).scaledToFit()
                    .frame(width: BoardLayout.glyph, height: BoardLayout.glyph).accessibilityHidden(true)
            }
            if let symbol = control.symbol {
                Image(systemName: symbol).font(.icon(.micro, .value)).frame(width: BoardLayout.rowButton)
            }
            if let title = control.title {
                Text(title).font(.scaled(.caption, .value)).lineLimit(1).truncationMode(.middle).mayCutOff()
            }
        }
        .foregroundStyle(Theme.Look.Board.value)
        .padding(.horizontal, control.title == nil ? 0 : BoardLayout.sheetRowSpace)
        .frame(height: BoardLayout.rowButton)
        .background(Theme.Look.Board.button, in: Capsule())
        .contentShape(Capsule())
    }
}

/// The sheet on the window's state. Opening it scans nothing (D94); once a browser shown as running quits it scans again, as the page
/// does (B12). Scan, Clean, Undo, Quit and the tabs' calls are the page's own.
struct BoardBrowsersSheetHost: View {
    let state: AppState
    @Environment(\.permissions) private var permissions
    @Environment(\.windowVisible) private var windowVisible

    var body: some View {
        let browsers = state.browsers
        TimelineView(.periodic(from: .now, by: 60)) { context in
            BoardSheetFrame(close: close) {
                BoardBrowsersSheetView(browsers: browsers, now: context.date, finderOff: finderOff, trail: state.boardCrumb(now: context.date),
                                       saved: state.foundTotals[AppState.Screen.browsers.rawValue],
                                       accessAllowed: permissions?.observation(.fullDiskAccess).isObserved == true, freed: state.trashFreedLine(on: .browsers),
                                       kept: state.keptList(.browsers, now: context.date), actions: actions)
                    .boardHold(state.boardHold(for: .browsers))
            }
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { note in
            guard windowVisible,
                  let id = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier else { return }
            Task { await browsers.browserQuit(id, stillRunning: BrowsersQuit.listed) }
        }
        // Showing the window again catches up on a quit it missed; opening the sheet scans nothing (D94, AC11).
        .onChange(of: windowVisible) { _, visible in
            if visible { browsers.scanIfQuit(stillRunning: BrowsersQuit.listed) }
        }
        // A quit seen while a scan, a Clean or Undo held scanning scans once the hold ends.
        .onChange(of: scanFree) { _, free in
            if free, windowVisible { browsers.scanIfQuit(stillRunning: BrowsersQuit.listed) }
        }
        // With no list, core's discovery names the browsers a scan counts through; it opens no profile and scans nothing.
        .onChange(of: browsers.report == nil && windowVisible, initial: true) { _, shows in
            if shows { browsers.discover() }
        }
        // The Open tabs line lasts while the sheet is open (D203); a close that answered after the sheet went leaves none behind.
        .onAppear { browsers.tabs.endNotice() }
        .onDisappear {
            browsers.tabs.endNotice()
            browsers.closeDetail()
        }
        // The Finder probe runs when a line with Empty Trash appears, so a switched-off Finder shows before it is pressed (R9).
        .task(id: browsers.notice?.trashed) { if (browsers.notice?.trashed ?? 0) > 0 { _ = permissions?.refresh([.finderAutomation]) } }
    }

    private var scanFree: Bool {
        let browsers = state.browsers
        return !browsers.ownScanRunning && !browsers.isWorking && !browsers.undoStands && browsers.scanWaitsFor == nil
    }

    private var finderOff: Bool {
        if case .blocked? = permissions?.observation(.finderAutomation) { return true }
        return false
    }

    private func close() { state.boardSheet = nil }

    private var actions: BoardBrowsersSheetView.Actions {
        let state = state
        let permissions = permissions
        return BoardBrowsersSheetView.Actions(
            close: close,
            trailBack: { state.boardBack(steps: $0) },
            clean: { profile in
                _ = state.browsers.requestClean(profile: profile, quit: { await BrowsersQuit.forClean($0, state: state) }) { copy, decide in
                    ConfirmDialog.confirmMove(copy, unavailable: { decide(false) }, finish: decide)
                }
            },
            // The Trash row's own preview and red confirmation (D28). The shared route ends Browsers' Undo when a run emptied the Trash.
            emptyTrash: { state.emptyTrashAfterLargeFilesMove(on: .browsers) { state.browsers.trashEmptiedHere() } },
            openAutomation: { _ = permissions?.openSystemSettings(.finderAutomation) },
            reviewAccess: { permissions?.showGuide(.fullDiskAccess) },
            openSafari: { bundleID in
                if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                    NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
                }
            },
            removeExtension: { item, profile in BrowserExtensionPage.open(item.id, in: profile) },
            openAISettings: { BrowserAISettings.open(in: $0) },
            quit: { BrowsersQuit.line($0, state: state) },
            refusal: { $0.isRunning ? BrowsersQuit.refusal($0, state: state) : nil })
    }
}
