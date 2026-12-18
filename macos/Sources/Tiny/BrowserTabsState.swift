import Foundation
import Observation
import TinyEngine
import os

// Open tabs on the Browsers page (B3, B14, B22, B26; R10;
// task 09), one state per browser. Opening a running browser's detail only reads what macOS would answer (no prompt); macOS asks
// once per browser, from the person's `Allow…` (B22), never at launch or in a scan. A close happens at once; the notice offers Undo,
// which opens each closed address again in its browser (B14). Every call to a browser has a deadline: one that does not answer shows a
// line and a retry, and the page never waits on it.
//
// A close and an Undo change the person's browser, so each claims the app's one `ActionState` guard and writes its in-flight marker,
// as a Clean does; the guard holds until the browser's own answer, even one that comes after the page's deadline. A close past the
// deadline is pending: a late "closed" still gets its Undo. A row leaves the list only when the browser said it closed, and the list
// is read again after every close and Undo, so a Safari tab's place (window and index) is never used once tabs moved.
//
// Public API
//   BrowserTabsState(source:actions:deadline:settle:)
//                                                the tabs of every browser the page has opened
//   BrowserTabsState.Phase                       one browser's card: checking, the Allow gate, asking, denied, loading, the list,
//                                                not open, or a problem
//   open(_:) / allow(_:) / close(_:in:replacing:) / undo() / dismissNotice() / endNotice() / toggleExpanded(_:)
//   canClose(_:)                                 whether a row's Close can start now (no other action, no close or read under way)
//   BrowserTabsState.notice                      "Closed <title>" with Undo, nil when nothing was closed
//   BrowserTabsState.onPastDeadline              what a check waits on for a close or a reopen past its deadline; unset in the app
//   BrowserTabsDeadline.after(_:) / run(_:)      a call that gives up after a deadline, leaving the call to finish on its own

/// The browser a tab call is for.
struct BrowserTabsTarget: Equatable, Sendable {
    let kind: FfiBrowserKind
    let bundleID: String
    /// The page's short name: "Chrome".
    let name: String
}

@MainActor @Observable
final class BrowserTabsState {
    enum Phase: Equatable {
        /// Reading what macOS would answer; nothing is asked.
        case checking
        /// Not asked yet: the `Allow…` gate.
        case needsAccess
        /// macOS's prompt is up.
        case asking
        /// The person said no, now or before: the gate points to Settings.
        case denied
        case loading
        case loaded([BrowserTab])
        /// The browser is not running (any more).
        case notRunning
        case failed(String)
    }

    struct Closed: Equatable {
        let tab: BrowserTab
        let target: BrowserTabsTarget
    }

    struct Notice: Equatable {
        let title: String
        var detail: String?
        /// Undo's tooltip: tabs are not tied to a profile, so a reopened address opens in the browser's last used profile.
        var undoHelp: String = ""
    }

    /// The line under a card's list after a close went wrong; `refresh` offers to read the list again.
    struct Problem: Equatable {
        let text: String
        var refresh = false
    }

    /// How many rows a card shows before `N more` (mock `tabsBlock`).
    static let shown = 5

    private(set) var phases: [FfiBrowserKind: Phase] = [:]
    /// Browsers whose card shows every tab, not the first five.
    private(set) var expanded: Set<FfiBrowserKind> = []
    /// Tabs whose close is under way: their button shows the spinner (FE-L2).
    private(set) var closing: Set<BrowserTab.Address> = []
    /// Closes the page stopped waiting for: the browser may still close them, and a late "closed" gets its Undo (B14).
    private(set) var pending: [BrowserTab.Address: Closed] = [:]
    /// Browsers whose list is read again after a close: no other close starts on the old places until it is in.
    private(set) var refreshing: Set<FfiBrowserKind> = []
    /// Why the last close in a browser's card failed; cleared by the next.
    private(set) var problems: [FfiBrowserKind: Problem] = [:]
    /// What Undo opens again, in the order closed.
    private(set) var closed: [Closed] = []
    private(set) var undoProblem: String?
    private(set) var reopening = false
    /// The notice was ended while its Undo ran (`endNotice`): it goes once the browsers have answered.
    @ObservationIgnored private var endsAfterReopen = false

    @ObservationIgnored private let source: any BrowserTabSource
    /// The app's one guard for changes: a close and an Undo hold it, so no Clean, Quit or other write runs beside them.
    @ObservationIgnored let actions: ActionState
    @ObservationIgnored private let deadline: BrowserTabsDeadline
    @ObservationIgnored private let settle: Duration
    /// The latest read per browser: an answer from an older one is dropped.
    @ObservationIgnored private var reads: [FfiBrowserKind: Int] = [:]
    /// Called each time a close or a reopen passes its deadline, once the state shows it and before it waits for the browser's own
    /// answer. The app leaves it unset; a check waits on it, so no check has to guess how long the deadline takes on a busy Mac.
    @ObservationIgnored var onPastDeadline: (() -> Void)?

    /// `deadline`: when the page stops waiting for a browser's answer and the card says it did not; `settle`: the wait after Undo before the
    /// list is read again, so the reopened tab is in it.
    init(source: any BrowserTabSource, actions: ActionState,
         deadline: BrowserTabsDeadline = .after(.seconds(SystemBrowserTabSource.scriptTimeout + 2)),
         settle: Duration = .milliseconds(600)) {
        self.source = source
        self.actions = actions
        self.deadline = deadline
        self.settle = settle
    }

    func phase(_ kind: FfiBrowserKind) -> Phase? { phases[kind] }

    var notice: Notice? {
        guard !closed.isEmpty else { return nil }
        let title = closed.count == 1 ? BrowsersCopy.closedTab(closed[0].tab.name) : BrowsersCopy.closedTabs(closed.count)
        var browsers: [String] = []
        for item in closed where !browsers.contains(item.target.name) { browsers.append(item.target.name) }
        return Notice(title: title, detail: undoProblem, undoHelp: BrowsersCopy.reopenHelp(browsers))
    }

    // MARK: Reading

    /// The card of a running browser came into view: read what macOS would answer, then the tabs when it already allows it. Never asks.
    @discardableResult
    func open(_ target: BrowserTabsTarget) -> Task<Void, Never>? {
        guard target.kind.tabSupport == .scriptable else { return nil }
        switch phases[target.kind] {
        case .asking?, .checking?, .loading?: return nil
        default: break
        }
        let read = nextRead(target.kind)
        if !isLoaded(target.kind) { phases[target.kind] = .checking }
        return Task {
            let access = await source.access(bundleID: target.bundleID)
            guard reads[target.kind] == read else { return }
            await answer(access, for: target, read: read)
        }
    }

    /// The person's `Allow…`: macOS shows its prompt the first time; the list follows a yes.
    @discardableResult
    func allow(_ target: BrowserTabsTarget) -> Task<Void, Never>? {
        guard target.kind.tabSupport == .scriptable, phases[target.kind] != .asking else { return nil }
        let read = nextRead(target.kind)
        phases[target.kind] = .asking
        return Task {
            let access = await source.requestAccess(bundleID: target.bundleID)
            guard reads[target.kind] == read else { return }
            await answer(access, for: target, read: read)
        }
    }

    private func answer(_ access: BrowserTabsAccess, for target: BrowserTabsTarget, read: Int) async {
        switch access {
        case .granted: await load(target, read: read)
        case .notDetermined: phases[target.kind] = .needsAccess
        case .denied: phases[target.kind] = .denied
        case .notRunning: phases[target.kind] = .notRunning
        case .unknown(let code): phases[target.kind] = .failed(BrowsersCopy.tabsAccessUnknown(target.name, code: code))
        }
    }

    private func load(_ target: BrowserTabsTarget, read: Int) async {
        if !isLoaded(target.kind) { phases[target.kind] = .loading }
        let source = source
        do {
            let tabs = try await deadline.run { try await source.tabs(kind: target.kind, bundleID: target.bundleID) }
            guard reads[target.kind] == read else { return }
            phases[target.kind] = .loaded(tabs)
        } catch {
            guard reads[target.kind] == read else { return }
            phases[target.kind] = phase(for: error, target: target, during: .read)
        }
    }

    private func nextRead(_ kind: FfiBrowserKind) -> Int {
        let read = (reads[kind] ?? 0) + 1
        reads[kind] = read
        return read
    }

    private func isLoaded(_ kind: FfiBrowserKind) -> Bool {
        if case .loaded? = phases[kind] { return true }
        return false
    }

    func toggleExpanded(_ kind: FfiBrowserKind) {
        if expanded.contains(kind) { expanded.remove(kind) } else { expanded.insert(kind) }
    }

    // MARK: Close and Undo

    /// A row's Close can start: no action holds the app's guard (another close included), no Undo runs, nothing of this browser waits
    /// for an answer, and its list is not being read again.
    func canClose(_ kind: FfiBrowserKind) -> Bool { !actions.isRunning && settled(kind) }

    /// Nothing of this browser's tabs is under way here: no Undo, no close waiting for its answer, no list read after a close.
    private func settled(_ kind: FfiBrowserKind) -> Bool {
        !reopening && !refreshing.contains(kind) && !pending.values.contains { $0.target.kind == kind }
    }

    /// Closes the tab at once (B14, no confirmation); the notice offers Undo. Another action holding the app's guard refuses it with a line.
    /// `replacing` is the board sheet's close (widget-board D203): the notice then holds this close alone, so Undo reopens the last one.
    @discardableResult
    func close(_ tab: BrowserTab, in target: BrowserTabsTarget, replacing: Bool = false) -> Task<Void, Never>? {
        guard !closing.contains(tab.address), settled(target.kind) else { return nil }
        let marker = UUID()
        guard actions.beginTracked(marker, summary: BrowsersCopy.closeSummary(tab.name, in: target.name)) else {
            problems[target.kind] = Problem(text: actions.notice?.text ?? ActionCopy.busy.text)
            return nil
        }
        closing.insert(tab.address)
        problems[target.kind] = nil
        let item = Closed(tab: tab, target: target)
        let source = source
        // The browser's own call: the page may stop waiting at its deadline, but the guard waits for this.
        let call = Task.detached { try await source.close(tab, kind: target.kind, bundleID: target.bundleID) }
        return Task {
            var answer: Bool?
            do {
                answer = try await deadline.run { try await call.value }
                closing.remove(tab.address)
            } catch BrowserTabsError.pastDeadline {
                closing.remove(tab.address)
                pending[tab.address] = item
                problems[target.kind] = Problem(text: BrowsersCopy.closeUnconfirmed(target.name, title: tab.name), refresh: true)
                onPastDeadline?()
                // A late "closed" is still a close the person made: it gets its Undo. Anything else leaves the line and its Refresh.
                answer = try? await call.value
                pending[tab.address] = nil
            } catch {
                closing.remove(tab.address)
                switch phase(for: error, target: target, during: .close) {
                case .denied: phases[target.kind] = .denied
                case .notRunning: phases[target.kind] = .notRunning
                case .failed(let message): problems[target.kind] = Problem(text: message, refresh: true)
                default: break
                }
            }
            // The change is over once the browser answered: the guard goes, and the list is read again for the next close.
            actions.endTracked(marker)
            guard let answer else { return }
            answered(item, closed: answer, replacing: replacing)
            await reload(target)
        }
    }

    /// The browser answered: a closed tab leaves the list and joins Undo; a tab no longer where it was listed is said, and nothing
    /// closed.
    private func answered(_ item: Closed, closed done: Bool, replacing: Bool) {
        let kind = item.target.kind
        if done {
            remove(item.tab, from: kind)
            undoProblem = nil
            if replacing { closed = [] }
            closed.append(item)
            problems[kind] = nil
        } else {
            problems[kind] = Problem(text: BrowsersCopy.tabGone(item.tab.name))
        }
    }

    /// Reads the list again without showing it loading; the browser's Close buttons wait for it.
    private func reload(_ target: BrowserTabsTarget) async {
        refreshing.insert(target.kind)
        defer { refreshing.remove(target.kind) }
        await load(target, read: nextRead(target.kind))
    }

    private func remove(_ tab: BrowserTab, from kind: FfiBrowserKind) {
        guard case .loaded(let tabs)? = phases[kind] else { return }
        phases[kind] = .loaded(tabs.filter { $0.address != tab.address })
    }

    /// Opens every closed address again in its browser, then reads those browsers' lists again. A reopen past the deadline (the
    /// browser still launching) is waited for, as a close is: the guard and Undo (its button "Opening…") hold until the browser
    /// answers, so a second press never opens the address twice.
    @discardableResult
    func undo() -> Task<Void, Never>? {
        guard !closed.isEmpty, !reopening else { return nil }
        let marker = UUID()
        guard actions.beginTracked(marker, summary: BrowsersCopy.reopenSummary(closed.count)) else {
            undoProblem = actions.notice?.text ?? ActionCopy.busy.text
            return nil
        }
        reopening = true
        let items = closed
        let source = source
        return Task {
            var left: [Closed] = []
            for item in items {
                let (url, bundleID) = (item.tab.url, item.target.bundleID)
                // The browser's own call: the page may stop waiting at its deadline, but Undo and the guard wait for this.
                let call = Task.detached { try await source.reopen(url, bundleID: bundleID) }
                do {
                    try await deadline.run { try await call.value }
                } catch BrowserTabsError.pastDeadline {
                    onPastDeadline?()
                    do { try await call.value } catch { left.append(item) }
                } catch {
                    left.append(item)
                }
            }
            actions.endTracked(marker)
            closed = endsAfterReopen ? [] : left
            undoProblem = closed.isEmpty ? nil : BrowsersCopy.reopenFailed(left.count)
            endsAfterReopen = false
            reopening = false
            var targets: [BrowserTabsTarget] = []
            for item in items where !left.contains(item) && !targets.contains(item.target) { targets.append(item.target) }
            guard !targets.isEmpty else { return }
            try? await Task.sleep(for: settle)
            for target in targets { await reload(target) }
        }
    }

    func dismissNotice() {
        guard !reopening else { return }
        closed = []
        undoProblem = nil
    }

    /// The notice goes now, or, while its Undo runs, once the browsers have answered: the board sheet's close (widget-board D203).
    func endNotice() {
        if reopening { endsAfterReopen = true } else { dismissNotice() }
    }

    // MARK: Words for a failure

    private enum Step { case read, close }

    private func phase(for error: any Error, target: BrowserTabsTarget, during step: Step) -> Phase {
        switch error as? BrowserTabsError {
        case .denied?: return .denied
        case .notRunning?: return .notRunning
        case .timedOut?, .pastDeadline?:
            return .failed(step == .read ? BrowsersCopy.tabsNoAnswer(target.name) : BrowsersCopy.closeNoAnswer(target.name))
        case .failed?, nil: return .failed(step == .read ? BrowsersCopy.tabsUnread(target.name) : BrowsersCopy.closeFailed(target.name))
        }
    }
}

/// When the page stops waiting for a browser: a call that has not answered by then gives up with `BrowserTabsError.pastDeadline`. An
/// Apple Event cannot be cancelled, so the call is left to finish on its own; a caller that must know its late answer (a close) keeps
/// the call's own task and waits on it. The app's deadline is a time (`after(_:)`); a check can pass its own by hand, so that check
/// never races the clock.
struct BrowserTabsDeadline: Sendable {
    /// Starts one call's deadline. `pass` ends the call's wait and says whether the call was still waiting; it does nothing once the
    /// call answered.
    let start: @Sendable (_ pass: @escaping @Sendable () -> Bool) -> Void

    /// A call's wait ends `duration` after it began.
    static func after(_ duration: Duration) -> Self {
        Self { pass in
            Task.detached {
                try? await Task.sleep(for: duration)
                _ = pass()
            }
        }
    }

    func run<Value: Sendable>(_ call: @escaping @Sendable () async throws -> Value) async throws -> Value {
        let once = OSAllocatedUnfairLock(initialState: false)
        let claim: @Sendable () -> Bool = { once.withLock { taken in defer { taken = true }; return !taken } }
        return try await withCheckedThrowingContinuation { continuation in
            Task.detached {
                let result = await Result(catching: { try await call() })
                if claim() { continuation.resume(with: result) }
            }
            start {
                guard claim() else { return false }
                continuation.resume(throwing: BrowserTabsError.pastDeadline)
                return true
            }
        }
    }
}

extension Result where Failure == any Error {
    fileprivate init(catching body: () async throws -> Success) async {
        do { self = .success(try await body()) } catch { self = .failure(error) }
    }
}
