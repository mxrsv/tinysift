import AppKit
import Observation
import TinyEngine

// What the board's Applications sheet shows and does (spec 2026-12-13-widget-board, track B; D97, D207 to D217; renders "TinySift —
// Applications Sheet" and "— Uninstall"), from `UninstallState`, `CaskState` and the Applications table's own logic (`AppsTableModel`).
// Logic only. It adds no route: an uninstall goes through `UninstallState`, an update through `CaskState` and `AppsFlows`, a quit through
// `AppQuitControl` and the app's one confirmation.
//
// Public API
//   BoardApplicationsSheet         the sheet's state: its face, filter and sort, the row and toolbar presses, Back and Close
//   BoardApplicationsSheet.Line    the result line under the header: an update running or done, an uninstall's result, a refused quit, a wait
//   BoardApplicationsSheet.Segment what the list lists: the installed apps, or what removed ones left (`LeftoversSwitch`)
//   BoardApplicationsSheet.caption the header's caption: how many apps, in the tile's words

@MainActor @Observable
final class BoardApplicationsSheet {
    /// What fills the sheet's frame. One at a time: the review, the update review and the report take the list's place (D97, D213).
    enum Face: Equatable { case list, review, updates, report }

    /// What the list face lists.
    enum Segment: CaseIterable { case installed, leftovers }

    /// The result line under the header.
    struct Line: Equatable {
        enum Action: Equatable {
            case stopMeasurement
            case stopUpdate(enabled: Bool)
            case done
            case showDetails
            /// The command that removes an app only Terminal can.
            case copyCommand(String)
            /// Homebrew again, for an app already in the Trash; `enabled` is false while it runs.
            case retryHomebrew(enabled: Bool)
        }

        let mark: BoardToolMark
        var title = ""
        /// An update run that ended with every app updated: how many, which the view words (`CaskCopy.updatedSpoken`).
        var updated: Int?
        var detail: String?
        var action: Action?
        /// What the line's × clears; nil draws no ×.
        var dismiss: Dismiss?
        /// The uninstall's way on to the freed space, after Show Details.
        var trash: Trash?

        enum Trash: Equatable { case empty, openAutomation }

        enum Dismiss: Equatable { case wait, quit, payoff, ask, homebrew }
    }

    static let title = "Applications"

    /// `128 apps`: the tile's count in the tile's words (D209); empty until the names are in.
    static func caption(listing: UninstallState.Listing, sizing: [FfiInstalledApp]?) -> String {
        let count: Int
        if let sizing {
            count = sizing.count
        } else if case .loaded(let apps) = listing {
            count = apps.count
        } else {
            return ""
        }
        return "\(count) \(count == 1 ? "app" : "apps")"
    }

    /// The segment picked. The Leftovers one draws only with its switch on (`shownLeftovers`).
    /// Picking one, a filter or a sort lets go of the row Search opened the sheet at, and it or a held press (`waitPressed`) drops an ask
    /// from another sheet: the person has moved on (D300, D284).
    var segment = Segment.installed { didSet { if segment != oldValue { movedOn() } } }
    var query = "" { didSet { if query != oldValue { movedOn() } } }
    var sort = AppsTableSort() { didSet { movedOn() } }
    /// The app Search opened the sheet for, by bundle path (D284): its row is scrolled to, focused and drawn as under the pointer.
    private(set) var shownApp: String?
    /// The list still has to bring that row into view. Once it has, with every size in, it never scrolls or takes the focus for it again.
    private(set) var revealing = false
    /// The bundle path of the app whose quit question or quit is under way (D210).
    private(set) var quitting: String?
    /// Apps whose quit was asked for and did not happen: their next `Uninstall…` opens the review, with its app-running banner (D216).
    private(set) var failedQuits: Set<String> = []
    /// What the result line says about a quit that did not happen (D216).
    private(set) var quitLine: String?
    /// The app whose `Uninstall…` was pressed and only a command in Terminal removes (D321); its line carries the command.
    private(set) var onlyTerminal: FfiInstalledApp?
    /// A press on a control held by other work: the result line names the wait while it lasts.
    var waitPressed = false { didSet { if waitPressed { (asked, askedUpdate) = (nil, nil) } } }
    /// The review on its way or on screen was asked for by another sheet (`answer`): Back goes to that sheet, not to the list.
    private(set) var returnsOnBack = false
    /// Another sheet's `Uninstall…`, until it can be answered.
    private(set) var asked: BoardUninstallAsk?
    /// Search's `Update…` (D340), until it can be answered.
    private(set) var askedUpdate: BoardUpdateAsk?
    /// Counts the asks and the times the sheet closed: a quit under way opens its review only while this has not moved.
    @ObservationIgnored private var generation = 0
    /// Show Details was pressed: the report takes the sheet's place while the run's result stands (D213).
    private(set) var reportOpen = false

    @ObservationIgnored let uninstall: UninstallState
    @ObservationIgnored let cask: CaskState
    @ObservationIgnored let actions: ActionState
    /// Newer versions from anywhere but Homebrew; nil in scenes and checks that ask nobody.
    @ObservationIgnored let releases: AppReleasesState?
    /// Nil where the sheet has no Leftovers list.
    @ObservationIgnored let leftovers: LeftoversState?
    @ObservationIgnored private let measuring: @MainActor () -> Bool
    @ObservationIgnored private let isLive: @MainActor (String) -> Bool
    @ObservationIgnored private let resolveQuit: (_ path: String, _ name: String) async -> AppQuit.Resolution
    /// Done on a finished update run (`AppsFlows.finish`): the lists it changed are read again. Set by the host.
    @ObservationIgnored var finishRun: () -> Task<Void, Never>? = { nil }
    /// A row's `Update` while a finished run's result still stands (`AppsFlows.updateAfterRun`). Set by the host.
    @ObservationIgnored var updateAfterRun: (String) -> Task<Void, Never>? = { _ in nil }
    /// What the Finder Automation probe last read. Set by the host.
    @ObservationIgnored var finder: @MainActor () -> PermissionObservation = { .checking }
    /// Back to the sheet this one was opened from. Set by the host.
    @ObservationIgnored var leave: () -> Void = {}
    /// False once the sheet has left the screen: a quit that ends later opens no review behind it.
    @ObservationIgnored var isShown: () -> Bool = { true }

    init(uninstall: UninstallState, cask: CaskState, actions: ActionState, leftovers: LeftoversState? = nil,
         releases: AppReleasesState? = nil, measuring: @escaping @MainActor () -> Bool,
         isLive: @escaping @MainActor (String) -> Bool = { BoardApplicationsSheet.isRunning(path: $0) },
         resolveQuit: @escaping (_ path: String, _ name: String) async -> AppQuit.Resolution) {
        self.uninstall = uninstall
        self.cask = cask
        self.actions = actions
        self.leftovers = leftovers
        self.releases = releases
        self.measuring = measuring
        self.isLive = isLive
        self.resolveQuit = resolveQuit
        // The last sheet went during a leftovers move: this one opens on it, so its Stop and its report are seen.
        if leftovers?.holdsSheet == true { segment = .leftovers }
    }

    static func isRunning(path: String) -> Bool {
        NSWorkspace.shared.runningApplications.contains { !$0.isTerminated && $0.bundleURL?.standardizedFileURL.path == path }
    }

    var face: Face {
        if uninstall.isOpen { return .review }
        if case .reviewing(.updates) = cask.flow { return .updates }
        if releases?.reviewing != nil { return .updates }
        if reportOpen, uninstall.payoff?.report != nil { return .report }
        return .list
    }

    /// Search's `Show in Applications`: the list at that app's row, once it is listed. Nothing is pressed for the person. A leftovers move
    /// keeps the sheet it holds.
    func show(_ path: String) {
        guard leftovers?.holdsSheet != true else { return }
        segment = .installed
        query = ""
        asked = nil
        shownApp = path
        revealing = true
    }

    /// The list stands at the shown app's row. While sizes arrive the rows still change their order, so the reveal stays for that.
    func revealed() {
        if !sizing { revealing = false }
    }

    /// The keyboard focus went to a row: another one than the shown app's takes its place.
    func focused(_ id: String?) {
        guard let id, Self.rowID(of: id) != shownApp else { return }
        shownApp = nil
    }

    /// The person turned to something else here: the row Search showed and an ask from another sheet both go.
    private func movedOn() {
        shownApp = nil
        asked = nil
        askedUpdate = nil
    }

    // MARK: Segments

    /// The Leftovers list on screen; nil while the installed apps are, or with its switch off.
    var shownLeftovers: LeftoversState? { segment == .leftovers && offersLeftovers ? leftovers : nil }
    var offersLeftovers: Bool { leftovers != nil && LeftoversSwitch.isOn }

    /// How many apps a segment lists; nil until it is known.
    func count(_ segment: Segment) -> Int? {
        switch segment {
        case .installed:
            if let sizing = uninstall.sizing { return sizing.count }
            if case .loaded(let apps) = uninstall.listing { return apps.count }
            return nil
        case .leftovers: return leftovers?.found.map { $0.apps.count + $0.unsure.count }
        }
    }

    // MARK: List

    var homebrewOn: Bool { cask.homebrew != .missing }
    var updates: [CaskUpdate] { homebrewOn ? cask.updates : [] }
    var sizing: Bool { uninstall.sizing != nil }
    /// The newer versions of listed apps that Homebrew does not update.
    var newer: [AppRelease] {
        releases?.offered(in: uninstall.sizing ?? uninstall.apps, besides: updates) ?? []
    }
    var updateCount: Int { updates.count + newer.count }

    func rows(running: Set<String>) -> [AppsTableRow] {
        let all = AppsTableModel.rows(listed: uninstall.sizing ?? uninstall.apps, sizing: sizing, kinds: uninstall.kinds,
                                      details: uninstall.details, failed: uninstall.detailsFailed, running: running, updates: updates, releases: newer)
        return AppsTableModel.ordered(all, sort: sort, query: query, sizing: sizing)
    }

    /// The second line under a row's name, kept for a blocked row: why TinySift will not uninstall it while the row is under the pointer
    /// or has keyboard focus (D211, D320). `Running` sits inline after the name (`BoardApplicationsRow`), not here.
    static func caption(of row: AppsTableRow, active: Bool) -> String? {
        guard active else { return nil }
        return row.app.blockedReason.map(UninstallCopy.blocked) ?? (row.app.homebrew == nil ? nil : UninstallCopy.withHomebrew)
    }

    /// The names of a row's actions, after `#` in their focus ids.
    static let actionNames = ["quit", "open", "reveal", "uninstall"]

    /// The row a focus id belongs to: a row's own id is its bundle path, an action's is the path, `#` and its name.
    static func rowID(of focusID: String) -> String {
        for name in actionNames where focusID.hasSuffix("#" + name) { return String(focusID.dropLast(name.count + 1)) }
        return focusID
    }

    // MARK: Holds

    /// What holds every write the sheet starts: the disk measurement first (its line offers Stop), then another feature's scan.
    var wait: AppsTableWait? {
        if measuring() { return .measurement }
        if let scan = uninstall.scanElsewhere() { return .other(scan) }
        return nil
    }

    var uninstallBusy: Bool {
        quitting != nil || uninstall.isOpen || uninstall.isReplacingListing || uninstall.actions.isRunning || actions.pending != nil
            || cask.isExecuting || releases?.holds == true
    }

    /// A quit for an uninstall holds the update controls too: the review it opens must not land over an update flow (D213).
    var updateBusy: Bool { cask.holdsReview || cask.actions.isRunning || cask.refreshing || uninstall.isOpen || quitting != nil
        || releases?.holds == true }

    func uninstallControl(_ row: AppsTableRow) -> AppsTableControl {
        AppsTableModel.uninstall(picked: row, busy: uninstallBusy, wait: wait, quitFailed: failedQuits.contains(row.app.path))
    }

    var updateAllControl: AppsTableControl {
        let failed = if case .failed = cask.outdated { true } else { false }
        // Homebrew is one source of several: missing or failed, it only stands in the way when nothing else has an update.
        return AppsTableModel.updateAll(count: updateCount, checkFailed: updateCount == 0 && (failed || releases?.incomplete == true),
                                        checking: checkingUpdates, busy: updateBusy, wait: wait)
    }

    private var checkingUpdates: Bool {
        let checking = cask.outdated == .loading || cask.outdated == .idle
        return homebrewOn && checking || (releases.map { $0.checking || $0.checkedAt == nil } ?? false)
    }

    func rowUpdateControl(_ row: AppsTableRow, _ update: CaskUpdate) -> AppsTableControl {
        AppsTableModel.rowUpdate(to: update.to, name: row.app.name, busy: updateBusy, wait: wait)
    }

    func rowUpdateControl(_ release: AppRelease) -> AppsTableControl {
        AppsTableModel.rowUpdate(to: release.to, name: release.name, busy: updateBusy, wait: wait)
    }

    func isUpdating(_ update: CaskUpdate) -> Bool { cask.isExecuting && cask.currentToken == update.id }
    func isUpdating(_ release: AppRelease) -> Bool { releases?.current?.path == release.path }

    // MARK: Presses

    /// A row's `Uninstall…`. A running app is asked to quit first, through the app's confirmation (D210); the review opens once it has
    /// quit. An app whose quit did not happen opens its review at once, with the app-running banner (D216). Returns the work, for checks.
    @discardableResult
    func uninstallPressed(_ row: AppsTableRow) -> Task<Void, Never>? {
        returnsOnBack = false
        movedOn()
        return startUninstall(row)
    }

    /// Another sheet's `Uninstall…` (D300). It waits here until it can be answered, with a line that says for what; the person moving on in
    /// this sheet, its × or leaving drops it. A newer ask also ends one whose app is still quitting: that app's review does not open.
    func ask(_ ask: BoardUninstallAsk) {
        generation += 1
        returnsOnBack = false
        segment = .installed
        shownApp = nil
        askedUpdate = nil
        asked = ask
    }

    /// Search's `Update…` (D340): waits until the list, and for every app the update check, is read; the person moving on drops it.
    /// A run under way or its result keeps the sheet: opening a review would close a result nobody has seen.
    func ask(_ ask: BoardUpdateAsk) {
        segment = .installed
        shownApp = nil
        asked = nil
        let holds = cask.isExecuting || cask.report != nil || releases?.isRunning == true || releases?.report != nil
        askedUpdate = holds ? nil : ask
    }

    var canAnswerUpdate: Bool {
        guard let askedUpdate, namesAreIn, face == .list, !updateBusy, wait == nil else { return false }
        return askedUpdate != .all || !checkingUpdates
    }

    /// Answers it as this sheet's own press: the review opens, or the result line says what holds it. An app with no update any more stays a row.
    @discardableResult
    func answerUpdate(running: Set<String>) -> Task<Void, Never>? {
        guard canAnswerUpdate, let ask = askedUpdate else { return nil }
        askedUpdate = nil
        switch ask {
        case .all: return updateAllPressed()
        case .app(let path):
            query = ""
            guard let row = rows(running: running).first(where: { $0.app.path == path }) else { return nil }
            if let update = row.update { return updatePressed(row, update) }
            if let release = row.release { updatePressed(release) }
            return nil
        }
    }

    var namesAreIn: Bool {
        guard !uninstall.isReplacingListing else { return false }
        if case .loaded = uninstall.listing { return true }
        return sizing
    }

    private func listed(_ path: String) -> FfiInstalledApp? { (uninstall.sizing ?? uninstall.apps).first { $0.path == path } }

    /// The ask can be answered now: at once for an app that cannot be uninstalled, else once nothing holds the list's own press.
    var canAnswer: Bool {
        guard let asked else { return false }
        if case .failed = uninstall.listing { return true }
        guard namesAreIn else { return false }
        guard let app = listed(asked.path), app.blockedReason == nil, app.homebrew?.refusal == nil else { return true }
        return face == .list && wait == nil && !uninstallBusy
    }

    /// Answers the ask as this list's own press on that app; one that can never open says why on the result line. A list that could not be
    /// read says that itself.
    @discardableResult
    func answer(running: Set<String>) -> Task<Void, Never>? {
        guard canAnswer, let ask = asked else { return nil }
        asked = nil
        if case .failed = uninstall.listing { return nil }
        query = ""
        guard let row = rows(running: running).first(where: { $0.app.path == ask.path }) else {
            quitLine = AppsTableCopy.notListed(ask.name)
            return nil
        }
        if let reason = row.app.blockedReason {
            quitLine = UninstallCopy.blocked(reason)
            return nil
        }
        returnsOnBack = row.app.homebrew?.refusal == nil
        return startUninstall(row)
    }

    private func startUninstall(_ row: AppsTableRow) -> Task<Void, Never>? {
        onlyTerminal = nil
        // Said before a running app is asked to quit: nothing here would follow.
        if row.app.homebrew?.refusal != nil {
            quitLine = nil
            onlyTerminal = row.app
            return nil
        }
        let control = uninstallControl(row)
        guard control.enabled else {
            if control.waits { waitPressed = true }
            return nil
        }
        quitLine = nil
        let path = row.app.path
        let target = URL(fileURLWithPath: path).standardizedFileURL.path
        guard isLive(target), !failedQuits.contains(path) else { return openReview(path: path, name: row.app.name) }
        quitting = path
        let name = row.app.name
        let started = generation
        return Task {
            defer { quitting = nil }
            let resolution = await resolveQuit(target, name)
            guard isShown(), generation == started else { return }
            if wait != nil { waitPressed = true; return }
            switch await AppQuitControl.quit(resolution, actions: actions, postsRefusal: false,
                                                  ask: ActionCopy.requestBeforeUninstall(app:)) {
            case .gone:
                guard isShown(), generation == started else { return }
                // `uninstallBusy` counts this very quit; the review's own guards decide whether it can open.
                quitting = nil
                await openReview(path: path, name: name)?.value
            case .stillOpen:
                failedQuits.insert(path)
                quitLine = AppsTableCopy.quitRefused(name)
                actions.dismissNotice()  // the quit's own toast: the sheet's line says it once
            case .refused(let why):
                failedQuits.insert(path)
                quitLine = why
            case .unconfirmed:
                failedQuits.insert(path)
                quitLine = actions.notice?.text ?? AppsTableCopy.quitRefused(name)
                actions.dismissNotice()
            case .declined, .blocked:
                break
            }
        }
    }

    /// The review of the listed app at `path`: a relist gives it new ids, so the row is read again.
    private func openReview(path: String, name: String) -> Task<Void, Never>? {
        // An update flow that opened meanwhile keeps the sheet's place; the app has quit and the list shows it (D213).
        guard !cask.holdsReview else { return nil }
        let listed = (uninstall.sizing ?? uninstall.apps).first { $0.path == path }
        guard let listed, let review = uninstall.openReview(listed) else {
            actions.post(ActionNotice(tone: .warning, text: UninstallCopy.reviewAfterQuitUnavailable(name)))
            return nil
        }
        failedQuits.remove(path)
        reportOpen = false
        return review
    }

    /// `Update All (N)…`: after a finished run it closes the result as Done does, then opens the review of what is still outdated.
    @discardableResult
    func updateAllPressed() -> Task<Void, Never>? {
        asked = nil
        askedUpdate = nil
        let control = updateAllControl
        guard control.enabled else {
            if control.waits { waitPressed = true }
            return nil
        }
        shownApp = nil
        reportOpen = false
        let cask = cask, releases = releases, newer = newer.map(\.path)
        releases?.dismissReport()
        guard cask.report != nil else {
            releases?.open(newer)
            return cask.openUpdate(updates.map(\.id))
        }
        let reload = finishRun()
        return Task {
            await reload?.value
            // The fresh list may have brought one of these: Homebrew's update goes alone.
            let brewed = Set(cask.updates.compactMap(\.appPath))
            releases?.open(newer.filter { !brewed.contains($0) })
            if cask.openUpdate(cask.updates.map(\.id)) == nil, let reason = cask.waitReason {
                cask.actions.post(ActionNotice(tone: .info, text: reason))
            }
        }
    }

    /// A row's `Update`.
    @discardableResult
    func updatePressed(_ row: AppsTableRow, _ update: CaskUpdate) -> Task<Void, Never>? {
        movedOn()
        let control = rowUpdateControl(row, update)
        guard control.enabled else {
            if control.waits { waitPressed = true }
            return nil
        }
        reportOpen = false
        releases?.dismissReport()
        if cask.report != nil { return updateAfterRun(update.id) }
        return cask.openUpdate([update.id])
    }

    /// A row's `Update` for an app Homebrew does not manage: the review with that app alone, which updates it, or opens what does.
    func updatePressed(_ release: AppRelease) {
        movedOn()
        let control = rowUpdateControl(release)
        guard control.enabled else {
            if control.waits { waitPressed = true }
            return
        }
        reportOpen = false
        releases?.dismissReport()
        if cask.report != nil { _ = finishRun() }
        releases?.open([release.path])
    }

    // MARK: The update review's button

    /// What the review's button would update now: Homebrew's ticked apps, then the others.
    func chosenUpdates(running: Set<String>) -> Int { chosenCasks + (releases?.chosen(running: running).count ?? 0) }

    private var chosenCasks: Int { (cask.updatePreview?.updates ?? []).filter { cask.selection.contains($0.id) }.count }

    /// Why the button is off, in words; Homebrew's own reasons count only while one of its apps is ticked.
    func updateBlocked(running: Set<String>) -> String? {
        if chosenCasks > 0 { return cask.updateBlockedReason }
        return chosenUpdates(running: running) == 0 ? CaskStateCopy.nothingTicked : nil
    }

    func canUpdate(running: Set<String>) -> Bool {
        !cask.previewLoading && !cask.actions.isRunning && updateBlocked(running: running) == nil
    }

    /// The review's one button. Homebrew goes first: its review expires, the others' does not.
    @discardableResult
    func updateChosen(running: Set<String>) -> Task<Void, Never>? {
        guard canUpdate(running: running) else { return nil }
        let others = releases?.chosen(running: running) ?? []
        let casks = chosenCasks
        guard casks > 0 else {
            if case .reviewing = cask.flow { cask.close() }
            return releases?.update(others)
        }
        guard let first = cask.update() else { return nil }
        guard !others.isEmpty else {
            releases?.close()
            return first
        }
        let cask = cask
        return releases?.update(others, after: first, before: casks) { cask.report != nil }
    }

    /// Stop on the result line: Homebrew's part and the others', whichever runs, and what waits after it.
    func stopUpdates() {
        cask.cancel()
        releases?.stop()
    }

    /// Done on the result line.
    func finishUpdates() {
        releases?.dismissReport()
        if cask.report != nil { _ = finishRun() }
    }

    /// The list is in, or Check for Updates was pressed (`again`).
    func checkReleases(again: Bool = false) {
        guard let releases, namesAreIn else { return }
        let apps = uninstall.sizing ?? uninstall.apps
        if again { releases.check(apps) } else { releases.checkIfNeeded(apps) }
    }

    // MARK: Back and Close

    func showDetails() {
        guard uninstall.payoff?.report != nil else { return }
        shownApp = nil
        reportOpen = true
    }

    /// Back and Esc: the face that took the list's place goes and the list is back. A move under way stays (its Esc is Stop).
    func back() {
        switch face {
        case .list: break
        case .review:
            uninstall.close()
            if returnsOnBack {
                returnsOnBack = false
                leave()
            }
        case .updates: closeUpdateReview()
        case .report: reportOpen = false
        }
    }

    /// Close, a click on the dimmed board, or the sheet leaving the screen: an open review goes with the sheet, so none waits unseen with
    /// a live preview. False while a move runs: the sheet stays, as the page's sheet does.
    func close() -> Bool {
        guard uninstall.phase != .executing, leftovers?.isMoving != true else { return false }
        if uninstall.isOpen { uninstall.close() }
        closeUpdateReview()
        reportOpen = false
        asked = nil
        askedUpdate = nil
        generation += 1
        return true
    }

    private func closeUpdateReview() {
        if case .reviewing = cask.flow { cask.close() }
        releases?.close()
    }

    // MARK: Result line

    /// What an ask that cannot be answered yet is for.
    private var waitingAsk: String? {
        if let asked { return canAnswer ? nil : asked.name }
        guard let askedUpdate, !canAnswerUpdate else { return nil }
        switch askedUpdate {
        case .all: return AppsTableCopy.appUpdates
        case .app(let path): return listed(path)?.name ?? AppsTableCopy.appUpdates
        }
    }

    var line: Line? {
        // Over rows on screen: a list still being read says so itself.
        if let name = waitingAsk, sizing || !uninstall.apps.isEmpty {
            // What holds it keeps its own Stop.
            let stop: Line.Action? = if wait == .measurement { .stopMeasurement } else if cask.isExecuting { .stopUpdate(enabled: !cask.stopping) }
                else if let releases, releases.isRunning { .stopUpdate(enabled: !releases.stopping) } else { nil }
            let reason = wait?.text ?? (askedUpdate == .all && !updateBusy && checkingUpdates ? AppsTableCopy.checking : AppsTableCopy.busy)
            return Line(mark: .running, title: "\(reason).", detail: AppsTableCopy.opensAfter(name), action: stop,
                        dismiss: .ask)
        }
        if waitPressed, let wait {
            return Line(mark: .running, title: "\(wait.text).", action: wait == .measurement ? .stopMeasurement : nil, dismiss: .wait)
        }
        if case .updates? = cask.subject, let stage = cask.stage {
            let queue = (cask.updatePreview?.updates ?? []).filter { cask.selection.contains($0.id) }
            let current = queue.firstIndex { $0.id == cask.currentToken }
            let name = current.map { queue[$0].name } ?? "apps"
            return Line(mark: .running, title: "Updating \(name)…",
                        detail: current.map { Self.position($0, of: queue.count + (releases?.waiting.count ?? 0), stage) },
                        action: .stopUpdate(enabled: !cask.stopping))
        }
        if let releases, let app = releases.current {
            let place = releases.queue.firstIndex(of: app) ?? 0
            return Line(mark: .running, title: "Updating \(app.name)…",
                        detail: Self.position(releases.before + place, of: releases.before + releases.queue.count, releases.stage),
                        action: .stopUpdate(enabled: !releases.stopping))
        }
        if let onlyTerminal, let cask = onlyTerminal.homebrew, let refusal = cask.refusal {
            let words = UninstallCopy.homebrewRefusal(refusal, app: onlyTerminal.name)
            return Line(mark: .warning, title: words.title, detail: words.text, action: refusal == .neededByAnother ? nil : .copyCommand(cask.command),
                        dismiss: .homebrew)
        }
        if let quitLine { return Line(mark: .warning, title: quitLine, dismiss: .quit) }
        if let report = releases?.report { return updatedLine(report) }
        if case .updates? = cask.subject, let report = cask.report {
            let failed = report.failed.count
            guard failed > 0 else { return Line(mark: .symbol("checkmark"), updated: report.done.count, action: .done) }
            return Line(mark: .warning, title: "\(failed) \(failed == 1 ? "update" : "updates") failed",
                        detail: report.failed.first.map { "\($0.problem) \($0.recovery)" }, action: .done)
        }
        if let payoff = uninstall.payoff {
            if let homebrew = uninstall.homebrew, let left = UninstallCopy.homebrewLeft(homebrew.outcome, app: payoff.appName, emptied: uninstall.payoffTrash == .emptied) {
                return Line(mark: uninstall.retryingHomebrew ? .running : .warning, title: left.title, detail: left.text,
                            action: .retryHomebrew(enabled: !uninstall.retryingHomebrew), dismiss: .payoff)
            }
            if let figures = payoff.figures, payoff.report != nil {
                let trash = trashAction(figures)
                let refused = trash == .openAutomation && uninstall.payoffTrash == .refused
                let why = refused ? PermissionCopy.trashNotEmptied : trash == .openAutomation ? PermissionCopy.finderTurnedOff : nil
                let emptied = uninstall.payoffTrash == .emptied
                let detail = UninstallCopy.movedLine(payoff, figures: figures, emptied: emptied, offHomebrew: uninstall.homebrew?.outcome == .removed)
                return Line(mark: figures.notMoved.count > 0 || refused ? .warning : .symbol("trash"),
                            title: UninstallCopy.payoffCaption(payoff.appName, figures: figures),
                            detail: [detail, why].compactMap { $0 }.joined(separator: "\n"), action: .showDetails, dismiss: .payoff,
                            trash: trash)
            }
            return Line(mark: .warning, title: UninstallCopy.payoffCaption(payoff.appName, figures: nil), detail: payoff.unknownDetail,
                        dismiss: .payoff)
        }
        return nil
    }

    private static func position(_ index: Int, of count: Int, _ stage: CaskStage) -> String {
        "\(index + 1) of \(count)" + (stage == .downloading ? " · downloading" : "")
    }

    /// One result for the whole run: Homebrew's part, when it had one, and the others'.
    private func updatedLine(_ report: AppReleasesState.Report) -> Line {
        let homebrew: CaskRunReport? = if case .updates? = cask.subject { cask.report } else { nil }
        let failed = report.failed.count + (homebrew?.failed.count ?? 0), done = report.updated.count + (homebrew?.done.count ?? 0)
        guard failed > 0 else { return Line(mark: .symbol("checkmark"), updated: done, action: .done) }
        let why = report.failed.map { "\($0.name): \($0.problem)" } + (homebrew?.failed ?? []).map { "\($0.problem) \($0.recovery)" }
        return Line(mark: .warning, title: "\(failed) \(failed == 1 ? "update" : "updates") failed", detail: why.joined(separator: "\n"), action: .done)
    }

    /// Empty Trash beside an uninstall's result, as on the other tools' lines: System Settings instead while macOS keeps Finder from TinySift.
    private func trashAction(_ figures: HeroFigures.Uninstall) -> Line.Trash? {
        guard figures.movedBytes > 0, uninstall.payoffTrash != .emptied else { return nil }
        return switch finder() {
        case .blocked: .openAutomation
        case .observed: .empty
        default: uninstall.payoffTrash == .refused ? .openAutomation : .empty
        }
    }

    func dismiss(_ what: Line.Dismiss) {
        switch what {
        case .wait: waitPressed = false
        case .ask:
            asked = nil
            askedUpdate = nil
        case .quit: quitLine = nil
        case .homebrew: onlyTerminal = nil
        case .payoff: uninstall.dismissPayoff()
        }
    }
}
