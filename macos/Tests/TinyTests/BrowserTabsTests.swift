import AppKit
import Foundation
import TinyEngine
import os

/// Open tabs and whole-browser usage on the Browsers page (B3, B14, B22, B26; R9, R10;
/// task 09), on `FakeBrowserTabSource`: no browser is scripted, no prompt is shown, nothing opens.
/// Checks of what happens past the deadline run on a timed one and wait on the state's `onPastDeadline`; every other check gets a
/// `HandDeadline` that passes only when the check says so, so no answer the fake gives at once races the clock.
@MainActor enum BrowserTabsTests {
    private static let chrome = BrowserTabsTarget(kind: .chrome, bundleID: "com.google.Chrome", name: "Chrome")
    private static let youtube = BrowserTab(address: .id("101"), title: "YouTube", url: "https://www.youtube.com/watch?v=1")
    private static let github = BrowserTab(address: .id("102"), title: "Pull request #57", url: "https://github.com/mxrsv/tinysift/pull/57")
    private static let blank = BrowserTab(address: .id("103"), title: "", url: "about:blank")

    private static let safari = BrowserTabsTarget(kind: .safari, bundleID: "com.apple.Safari", name: "Safari")

    static func run() async throws {
        try await openingReadsAccessAndNeverAsks()
        try await allowAsksOnceThenLists()
        try await aGrantedBrowserListsAtOnceAndADeniedOneShowsTheGate()
        try await aBrowserThatDoesNotAnswerShowsALine()
        try await closeIsAtOnceAndUndoReopensTheAddress()
        try await severalClosesShareOneUndoAndAGoneTabLeavesNoUndo()
        try await safariClosesReadThePlacesAgain()
        try await aCloseAnsweredAfterTheDeadlineStillGetsItsUndo()
        try await aReopenAnsweredAfterTheDeadlineHoldsUndo()
        try await closeAndUndoHoldTheAppsGuard()
        try aBrowserWithoutAScriptHasNoList()
        try theScriptsAreSafeAndTheirAnswersRead()
        try theWholeBrowserUsageIsItsAppGroup()
        print("PASS: 13 Browsers tab checks (no prompt on open, Allow asks once, granted and denied, deadline, close and Undo, "
              + "one Undo for several, Safari places read again, a late close keeps Undo, a late reopen holds Undo, the app's guard and "
              + "marker, Firefox and Opera, "
              + "scripts and answers, whole-browser usage)")
    }

    /// A tab state on a fake source with its own guard, marker folder and deadline; `cleanup` removes the folder. `deadline` gives it a
    /// timed deadline; without one, its deadline passes only by hand.
    private struct Made {
        let state: BrowserTabsState
        let source: FakeBrowserTabSource
        let actions: ActionState
        let marker: InFlightMarker
        /// The page's deadline when it has no timed one: it passes only when the check says so.
        let deadline: HandDeadline
        let cleanup: () -> Void
    }

    private static func fixture(access: BrowserTabsAccess = .granted, tabs: [BrowserTab] = [youtube, github, blank], places: Bool = false,
                                deadline timed: Duration? = nil) -> Made {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-tabs-\(UUID().uuidString)")
        let marker = InFlightMarker(directory: directory)
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: marker)
        let source = FakeBrowserTabSource(access: access, tabs: tabs, places: places)
        let deadline = HandDeadline()
        let state = BrowserTabsState(source: source, actions: actions, deadline: timed.map(BrowserTabsDeadline.after) ?? deadline.deadline,
                                     settle: .zero)
        return Made(state: state, source: source, actions: actions, marker: marker, deadline: deadline,
                    cleanup: { try? FileManager.default.removeItem(at: directory) })
    }

    private static func make(access: BrowserTabsAccess = .granted, tabs: [BrowserTab] = [youtube, github, blank])
        -> (BrowserTabsState, FakeBrowserTabSource) {
        let made = fixture(access: access, tabs: tabs)
        return (made.state, made.source)
    }

    // MARK: Checks

    private static func openingReadsAccessAndNeverAsks() async throws {
        let (state, source) = make(access: .notDetermined)
        await state.open(chrome)?.value
        let calls = await source.calls
        try check(state.phase(.chrome) == .needsAccess, "not asked yet: the Allow gate")
        try check(calls == ["access com.google.Chrome"], "B22: opening reads what macOS would answer, nothing more: \(calls)")
    }

    private static func allowAsksOnceThenLists() async throws {
        let (state, source) = make(access: .notDetermined)
        await state.open(chrome)?.value
        await source.answerRequest(.granted)
        await state.allow(chrome)?.value
        let calls = await source.calls
        try check(calls == ["access com.google.Chrome", "request com.google.Chrome", "tabs chrome"], "Allow asks, then lists: \(calls)")
        try check(state.phase(.chrome) == .loaded([youtube, github, blank]), "the list follows a yes")
        try check(youtube.host == "youtube.com" && blank.name == "about:blank" && github.host == "github.com", "host without www, name falls back")
    }

    private static func aGrantedBrowserListsAtOnceAndADeniedOneShowsTheGate() async throws {
        let (state, source) = make()
        await state.open(chrome)?.value
        try check(state.phase(.chrome) == .loaded([youtube, github, blank]), "granted: the list without a prompt")
        let calls = await source.calls
        try check(!calls.contains { $0.hasPrefix("request") }, "nothing was asked")
        let (denied, deniedSource) = make(access: .denied)
        await denied.open(chrome)?.value
        let deniedCalls = await deniedSource.calls
        try check(denied.phase(.chrome) == .denied && deniedCalls == ["access com.google.Chrome"], "denied: the Settings gate, no tab read")
        let (asked, askedSource) = make(access: .notDetermined)
        await askedSource.answerRequest(.denied)
        await asked.allow(chrome)?.value
        try check(asked.phase(.chrome) == .denied, "a no to the prompt shows the Settings gate")
        let (gone, _) = make(access: .notRunning)
        await gone.open(chrome)?.value
        try check(gone.phase(.chrome) == .notRunning, "a browser that quit reads as not open")
    }

    private static func aBrowserThatDoesNotAnswerShowsALine() async throws {
        let made = fixture()
        defer { made.cleanup() }
        let (state, source) = (made.state, made.source)
        await source.hang(tabs: true)
        let read = state.open(chrome)
        await made.deadline.pass()
        await read?.value
        try check(state.phase(.chrome) == .failed(BrowsersCopy.tabsNoAnswer("Chrome")), "no answer is a line with a retry: \(String(describing: state.phase(.chrome)))")
        // The app's deadline is a time: a call that never answers gives up at it.
        let started = ContinuousClock.now
        var gaveUp = false
        do {
            try await BrowserTabsDeadline.after(.milliseconds(80)).run { try await Task.sleep(for: .seconds(30)) }
        } catch BrowserTabsError.pastDeadline {
            gaveUp = true
        }
        let waited = ContinuousClock.now - started
        try check(gaveUp && waited < .seconds(2), "the page gives up at its deadline: \(waited)")
        await source.hang(tabs: false)
        await state.open(chrome)?.value
        try check(state.phase(.chrome) == .loaded([youtube, github, blank]), "Try Again reads again")
        await source.failClose(with: .timedOut)
        await state.close(youtube, in: chrome)?.value
        try check(state.problems[.chrome] == .init(text: BrowsersCopy.closeNoAnswer("Chrome"), refresh: true) && state.notice == nil,
                  "AppleScript's own timeout says so, offers Refresh and no Undo")
        try check(state.phase(.chrome) == .loaded([youtube, github, blank]) && state.closing.isEmpty, "the row stays, its spinner ends")
    }

    private static func closeIsAtOnceAndUndoReopensTheAddress() async throws {
        let (state, source) = make()
        await state.open(chrome)?.value
        await state.close(youtube, in: chrome)?.value
        try check(state.phase(.chrome) == .loaded([github, blank]), "B14: the tab leaves the list at once")
        try check(state.notice?.title == "Closed YouTube", "the notice names the tab: \(state.notice?.title ?? "")")
        let closed = await source.closed
        try check(closed == ["chrome 101"], "the close names the tab: \(closed)")
        await state.undo()?.value
        let reopened = await source.reopened
        try check(reopened == ["com.google.Chrome https://www.youtube.com/watch?v=1"], "Undo opens the same address in that browser: \(reopened)")
        try check(state.notice == nil, "the notice goes once the tab is back")
        let calls = await source.calls
        try check(calls.filter { $0 == "tabs chrome" }.count == 3, "the list is read again after the close and after Undo: \(calls)")
        await source.failReopen()
        await state.close(github, in: chrome)?.value
        await state.undo()?.value
        try check(state.notice?.detail == BrowsersCopy.reopenFailed(1) && state.notice?.title == "Closed Pull request #57",
                  "a reopen that failed keeps its Undo and says so")
    }

    private static func severalClosesShareOneUndoAndAGoneTabLeavesNoUndo() async throws {
        let (state, source) = make()
        await state.open(chrome)?.value
        await state.close(youtube, in: chrome)?.value
        await state.close(github, in: chrome)?.value
        try check(state.notice?.title == BrowsersCopy.closedTabs(2), "two closes, one notice: \(state.notice?.title ?? "")")
        state.dismissNotice()
        try check(state.notice == nil, "closing the notice ends its Undo")
        // The person closed it in the browser since the list was read.
        await source.closeInBrowser(blank)
        await state.close(blank, in: chrome)?.value
        try check(state.notice == nil && state.problems[.chrome] == .init(text: BrowsersCopy.tabGone("about:blank")),
                  "a tab already gone is said, with nothing to undo: \(String(describing: state.problems[.chrome]))")
        try check(state.phase(.chrome) == .loaded([]), "and the list read again no longer has it")
        let made = fixture()
        defer { made.cleanup() }
        await made.state.open(chrome)?.value
        await made.source.closeAnswers(false)
        await made.state.close(youtube, in: chrome)?.value
        try check(made.state.phase(.chrome) == .loaded([youtube, github, blank]) && made.state.notice == nil,
                  "a row leaves the list only when the browser said it closed")
    }

    /// Safari's tabs have no id: a close names the window and the place. Closing B then C closes C, never D, because the list is read
    /// again after each close; a place that holds another address now (an old list, or an address that differs only in case) closes
    /// nothing.
    private static func safariClosesReadThePlacesAgain() async throws {
        let tabs = ["A", "B", "C", "D", "E"].map { BrowserTab(address: .place(window: "9", index: 0), title: $0, url: "https://\($0.lowercased()).com/") }
        let made = fixture(tabs: tabs, places: true)
        defer { made.cleanup() }
        let (state, source) = (made.state, made.source)
        await state.open(safari)?.value
        guard case .loaded(let first)? = state.phase(.safari) else { throw CheckFailure(message: "Safari's list") }
        try check(first.map(\.address) == (1...5).map { .place(window: "9", index: $0) }, "Safari's tabs by place: \(first)")
        await state.close(first[1], in: safari)?.value
        guard case .loaded(let second)? = state.phase(.safari) else { throw CheckFailure(message: "Safari's list after a close") }
        try check(second.map(\.title) == ["A", "C", "D", "E"] && second[1].address == .place(window: "9", index: 2),
                  "the list is read again: C is now second: \(second)")
        await state.close(second[1], in: safari)?.value
        let closed = await source.closed
        try check(closed == ["safari B", "safari C"], "closing B then C closes C, not D: \(closed)")
        // An old list's place for C: E is there now, and its address is not the one listed.
        await state.close(first[2], in: safari)?.value
        let still = await source.closed
        try check(still == ["safari B", "safari C"] && state.problems[.safari] == .init(text: BrowsersCopy.tabGone("C")),
                  "a place holding another address closes nothing and says so: \(still)")
        try check(state.notice?.title == BrowsersCopy.closedTabs(2), "only what closed has Undo")
        let upper = BrowserTab(address: .place(window: "9", index: 1), title: "A", url: "https://A.com/")
        await state.close(upper, in: safari)?.value
        let cased = await source.closed
        try check(cased == ["safari B", "safari C"], "an address differing only in case is another address: \(cased)")
        try check(state.notice?.undoHelp == "Opens in Safari's last used profile", "Undo says where the tab opens: \(state.notice?.undoHelp ?? "")")
    }

    /// B14: a close the page stopped waiting for still gets its Undo when the browser later says it closed; one that never confirms
    /// keeps the line with Refresh and adds no Undo.
    private static func aCloseAnsweredAfterTheDeadlineStillGetsItsUndo() async throws {
        let made = fixture(deadline: .milliseconds(80))
        defer { made.cleanup() }
        let (state, source) = (made.state, made.source)
        await state.open(chrome)?.value
        await source.hang(close: true)
        let task = state.close(youtube, in: chrome)
        try await pastDeadline(state)
        try check(state.problems[.chrome] == .init(text: BrowsersCopy.closeUnconfirmed("Chrome", title: "YouTube"), refresh: true),
                  "past the deadline: Couldn't confirm, with Refresh: \(String(describing: state.problems[.chrome]))")
        try check(state.pending[youtube.address] != nil && state.notice == nil && state.closing.isEmpty && !state.canClose(.chrome),
                  "the close is pending, nothing to undo yet, and no other close starts")
        try check(made.actions.isRunning && made.marker.pending.count == 1, "the guard and the marker hold until the browser answers")
        await source.answerClose(.success(true))
        await task?.value
        try check(state.notice?.title == "Closed YouTube" && state.pending.isEmpty && state.problems[.chrome] == nil,
                  "a late closed gets its Undo: \(state.notice?.title ?? "")")
        try check(state.phase(.chrome) == .loaded([github, blank]), "and the list is read again")
        try check(!made.actions.isRunning && made.marker.pending.isEmpty, "the guard and the marker end with the answer")
        state.dismissNotice()
        let late = state.close(github, in: chrome)
        try await pastDeadline(state)
        await source.answerClose(.failure(BrowserTabsError.timedOut))
        await late?.value
        try check(state.notice == nil && state.problems[.chrome]?.refresh == true
                    && state.problems[.chrome]?.text == BrowsersCopy.closeUnconfirmed("Chrome", title: "Pull request #57"),
                  "a late timeout keeps Couldn't confirm and its Refresh, with no Undo")
        try check(!made.actions.isRunning && made.marker.pending.isEmpty && state.canClose(.chrome), "and frees the guard")
    }

    /// A reopen past the deadline (the browser still launching) holds the guard and Undo until the browser answers: a second press
    /// opens nothing, and the late answer consumes Undo.
    private static func aReopenAnsweredAfterTheDeadlineHoldsUndo() async throws {
        let made = fixture(deadline: .milliseconds(80))
        defer { made.cleanup() }
        let (state, source) = (made.state, made.source)
        await state.open(chrome)?.value
        await state.close(youtube, in: chrome)?.value
        await source.hang(reopen: true)
        let task = state.undo()
        try await pastDeadline(state)
        try check(state.reopening && state.notice != nil && made.actions.isRunning && made.marker.pending.count == 1,
                  "past the deadline the reopen is still waited for: the guard, the marker and the notice hold")
        try check(state.undo() == nil, "a second press starts nothing")
        await source.answerReopen(.success(()))
        await task?.value
        let reopened = await source.reopened
        try check(reopened == ["com.google.Chrome https://www.youtube.com/watch?v=1"], "the address opened once: \(reopened)")
        try check(!state.reopening && state.notice == nil && state.undo() == nil, "the late answer consumes Undo")
        try check(!made.actions.isRunning && made.marker.pending.isEmpty, "and frees the guard")
    }

    /// A close and an Undo change the browser: they claim the app's one guard with an in-flight marker, and a close while another action
    /// runs is refused with a line, nothing sent.
    private static func closeAndUndoHoldTheAppsGuard() async throws {
        let made = fixture()
        defer { made.cleanup() }
        let (state, source, actions, marker) = (made.state, made.source, made.actions, made.marker)
        await state.open(chrome)?.value
        let seen = Seen()
        await source.observe { seen.values.append((actions.isRunning, marker.pending.map(\.summary))) }
        await state.close(youtube, in: chrome)?.value
        await state.undo()?.value
        try check(seen.values.count == 2 && seen.values.allSatisfy { $0.0 && $0.1.count == 1 },
                  "the close and the reopen each ran under the guard with a marker: \(seen.values)")
        try check(seen.values[0].1 == [BrowsersCopy.closeSummary("YouTube", in: "Chrome")], "the marker names the close")
        try check(!actions.isRunning && marker.pending.isEmpty, "both released after")
        let other = UUID()
        try check(actions.beginTracked(other, summary: "Clean"), "another action takes the guard")
        try check(!state.canClose(.chrome) && state.close(github, in: chrome) == nil, "no close starts beside it")
        let closedWhileBusy = await source.closed
        try check(closedWhileBusy == ["chrome 101"] && state.problems[.chrome]?.text == ActionCopy.busy.text, "nothing was sent, and the line says why")
        actions.endTracked(other)
        try check(SystemBrowserTabSource.queue(for: "com.google.Chrome") === SystemBrowserTabSource.queue(for: "com.google.Chrome")
                    && SystemBrowserTabSource.queue(for: "com.google.Chrome") !== SystemBrowserTabSource.queue(for: "com.apple.Safari"),
                  "each browser has its own script queue: a slow one never delays another")
    }

    private static func aBrowserWithoutAScriptHasNoList() throws {
        try check(FfiBrowserKind.firefox.tabSupport == .firefox && FfiBrowserKind.opera.tabSupport == BrowserTabSupport.none,
                  "B26: Firefox says it cannot, Opera waits")
        try check([FfiBrowserKind.safari, .chrome, .brave, .edge, .vivaldi, .arc].allSatisfy { $0.tabSupport == .scriptable }, "six browsers list tabs")
        let (state, _) = make()
        try check(state.open(BrowserTabsTarget(kind: .firefox, bundleID: "org.mozilla.firefox", name: "Firefox")) == nil, "Firefox is never asked")
    }

    private static func theScriptsAreSafeAndTheirAnswersRead() throws {
        try check(BrowserTabScripts.literal(#"a"b\c"#) == #""a\"b\\c""#, "a literal escapes quotes and backslashes")
        let evil = BrowserTab(address: .place(window: "7", index: 2), title: "x", url: #"https://e.com/" & do shell script "x"#)
        let close = BrowserTabScripts.close(evil, kind: .safari, bundleID: "com.apple.Safari")
        try check(close.contains(#"is "https://e.com/\" & do shell script \"x""#), "an address can never end its literal")
        try check(close.contains("tab 2 of w") && close.contains(#"((id of w) as text) is "7""#), "Safari closes by window and place, checked by address")
        try check(close.contains("considering case"), "Safari's address check minds case")
        let cased = try appleScript("""
            considering case
                set same to ("https://a.com/X" is "https://a.com/x")
            end considering
            return same
            """)
        let ignored = try appleScript(#"return "https://a.com/X" is "https://a.com/x""#)
        try check(!cased.booleanValue && ignored.booleanValue, "AppleScript ignores case unless told: considering case tells it")
        let raised = try? appleScript("""
            set out to {}
            repeat with w in {1}
                try
                    error "slow" number \(BrowserTabScripts.timeoutError)
                on error errText number errNum
                    if errNum is \(BrowserTabScripts.timeoutError) then error errText number errNum
                end try
            end repeat
            return "swallowed"
            """)
        try check(raised == nil, "a timeout inside a window's try is passed on, not swallowed")
        for kind in [FfiBrowserKind.safari, .chrome, .arc] {
            try check(BrowserTabScripts.list(kind: kind, bundleID: "x.y").contains("if errNum is \(BrowserTabScripts.timeoutError) then error"),
                      "\(kind)'s list passes a timeout on")
        }
        for kind in [FfiBrowserKind.safari, .chrome, .arc] {
            let list = BrowserTabScripts.list(kind: kind, bundleID: "x.y")
            try check(list.hasPrefix(#"if not (application id "x.y" is running) then return "not-running""#), "a script never launches \(kind)")
            try check(list.contains("with timeout of \(SystemBrowserTabSource.scriptTimeout) seconds"), "a script has AppleScript's timeout")
        }
        try check(BrowserTabScripts.list(kind: .chrome, bundleID: "x").contains("incognito"), "Chromium leaves incognito windows out")
        let chromium = list(list(list("1", "2"), list("A", "B"), list("https://a.com", missing())))
        try check(BrowserTabScripts.tabs(from: chromium, kind: .chrome)
                    == [BrowserTab(address: .id("1"), title: "A", url: "https://a.com"), BrowserTab(address: .id("2"), title: "B", url: "")],
                  "Chromium's answer reads ids, titles and addresses; missing value is empty")
        let safari = list(list(NSAppleEventDescriptor(int32: 42), list("Apple"), list("https://apple.com")))
        try check(BrowserTabScripts.tabs(from: safari, kind: .safari) == [BrowserTab(address: .place(window: "42", index: 1), title: "Apple", url: "https://apple.com")],
                  "Safari's answer reads the window id and each tab's place")
        try check(SystemBrowserTabSource.access(0) == .granted && SystemBrowserTabSource.access(-1744) == .notDetermined
                    && SystemBrowserTabSource.access(-1743) == .denied && SystemBrowserTabSource.access(-600) == .notRunning,
                  "macOS's answers map to the gate's states")
        try check(SystemBrowserTabSource.error([NSAppleScript.errorNumber: -1712]) == .timedOut
                    && SystemBrowserTabSource.error([NSAppleScript.errorNumber: -1743]) == .denied, "AppleScript's errors map")
    }

    private static func theWholeBrowserUsageIsItsAppGroup() throws {
        let app = "/Applications/Google Chrome.app"
        let helper = "\(app)/Contents/Frameworks/Google Chrome Framework.framework/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Helper"
        let rows = [process(1, path: "\(app)/Contents/MacOS/Google Chrome", cpu: 40, memory: 1_000_000_000),
                    process(2, parent: 1, path: helper, cpu: 8, memory: 800_000_000),
                    process(3, path: "/Applications/Safari.app/Contents/MacOS/Safari", cpu: 90, memory: 5_000_000_000)]
        let groups = AppGroups.make(rows)
        let usage = try unwrapped(BrowserUsage.of(paths: [app], groups: groups, totalMemory: 16_000_000_000, cores: 8, locale: Locale(identifier: "en_US")))
        try check(usage.memory == ResourceFormat.bytes(1_800_000_000) && usage.memoryShare == 1_800_000_000 / 16_000_000_000,
                  "memory is the app's group, helpers in, Safari out: \(usage)")
        try check(usage.cpu == "6%", "CPU is the group's share of the whole Mac, as the CPU table reads it: \(usage.cpu ?? "")")
        try check(BrowserUsage.of(paths: ["/Applications/Brave Browser.app"], groups: groups, totalMemory: 1, cores: 8) == nil,
                  "a browser with no group in the sample shows nothing")
        let partial = AppGroups.make([rows[0], process(4, parent: 1, path: helper, cpu: nil, memory: nil)])
        try check(BrowserUsage.of(paths: [app], groups: partial, totalMemory: nil, cores: 8)?.memory?.hasSuffix("+") == true,
                  "an unmeasured helper makes the figure a floor")
    }

    // MARK: Helpers

    private static func process(_ pid: UInt32, parent: UInt32? = nil, path: String, cpu: Float?, memory: UInt64?) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: "p\(pid)", user: "alice", isCurrentUser: true, parentPid: parent, startTime: 10 + UInt64(pid),
                       cpuPercent: cpu, cpuMeasured: cpu != nil, memoryBytes: memory, executablePath: path, refusal: nil)
    }

    private static func list(_ items: NSAppleEventDescriptor...) -> NSAppleEventDescriptor {
        let list = NSAppleEventDescriptor.list()
        for (index, item) in items.enumerated() { list.insert(item, at: index + 1) }
        return list
    }

    private static func list(_ items: String...) -> NSAppleEventDescriptor { list(items.map { NSAppleEventDescriptor(string: $0) }) }

    private static func list(_ items: [NSAppleEventDescriptor]) -> NSAppleEventDescriptor {
        let list = NSAppleEventDescriptor.list()
        for (index, item) in items.enumerated() { list.insert(item, at: index + 1) }
        return list
    }

    private static func list(_ first: String, _ second: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        list([NSAppleEventDescriptor(string: first), second])
    }

    private static func missing() -> NSAppleEventDescriptor { NSAppleEventDescriptor(typeCode: 0x6D73_6E67) }

    /// Runs AppleScript that names no application: nothing is scripted, nothing launches.
    private static func appleScript(_ source: String) throws -> NSAppleEventDescriptor {
        var info: NSDictionary?
        guard let script = NSAppleScript(source: source) else { throw CheckFailure(message: "script") }
        let result = script.executeAndReturnError(&info)
        if let info { throw CheckFailure(message: "AppleScript: \(info)") }
        return result
    }

    @MainActor private final class Seen { var values: [(Bool, [String])] = [] }

    /// Waits until the state says a close or a reopen passed its deadline. The state wakes this, no clock does, so a check holds
    /// however late a busy Mac runs the deadline. A state that never says so fails the check after `limit` instead of hanging the gate.
    private static func pastDeadline(_ state: BrowserTabsState, limit: Duration = .seconds(30)) async throws {
        let wait = Wait()
        let giveUp = Task {
            guard (try? await Task.sleep(for: limit)) != nil else { return }
            wait.end(false)
        }
        state.onPastDeadline = { wait.end(true) }
        let passed = await withCheckedContinuation { wait.continuation = $0 }
        state.onPastDeadline = nil
        giveUp.cancel()
        try check(passed, "no close or reopen passed its deadline within \(limit)")
    }

    /// One wait, ended once: by the state, or by the limit.
    @MainActor private final class Wait {
        var continuation: CheckedContinuation<Bool, Never>?

        func end(_ passed: Bool) {
            continuation?.resume(returning: passed)
            continuation = nil
        }
    }

    private static func unwrapped<Value>(_ value: Value?) throws -> Value {
        guard let value else { throw CheckFailure(message: "missing value") }
        return value
    }
}

/// A scripted tab source: answers what a check sets, records every call, can hang until a check answers. With `places` it plays Safari:
/// tabs are listed by window and place, and a close checks the address at that place, case and all. Nothing reaches a browser.
/// An answer given before the call it is for began to wait is kept for it, so none is lost to the order two tasks happen to run in.
actor FakeBrowserTabSource: BrowserTabSource {
    private var accessAnswer: BrowserTabsAccess
    private var requestAnswer: BrowserTabsAccess = .granted
    private var list: [BrowserTab]
    private let places: Bool
    private var tabsHang = false
    private var closeHangs = false
    private var closeGate: CheckedContinuation<Result<Bool, any Error>, Never>?
    private var closeAnswer: Result<Bool, any Error>?
    private var closeResult = true
    private var closeError: BrowserTabsError?
    private var reopenFails = false
    private var reopenHangs = false
    private var reopenGate: CheckedContinuation<Result<Void, any Error>, Never>?
    private var reopenAnswer: Result<Void, any Error>?
    private var observer: (@MainActor @Sendable () -> Void)?
    private(set) var calls: [String] = []
    private(set) var closed: [String] = []
    private(set) var reopened: [String] = []

    init(access: BrowserTabsAccess, tabs: [BrowserTab], places: Bool = false) {
        accessAnswer = access
        list = tabs
        self.places = places
    }

    func answerRequest(_ access: BrowserTabsAccess) { requestAnswer = access }
    func hang(tabs: Bool) { tabsHang = tabs }
    /// The next closes wait until `answerClose` gives their answer.
    func hang(close: Bool) { closeHangs = close }
    func answerClose(_ answer: Result<Bool, any Error>) {
        guard let gate = closeGate else {
            closeAnswer = answer
            return
        }
        closeGate = nil
        gate.resume(returning: answer)
    }
    func closeAnswers(_ value: Bool) { closeResult = value }
    func failClose(with error: BrowserTabsError?) { closeError = error }
    func failReopen() { reopenFails = true }
    /// The next reopens wait until `answerReopen` gives their answer.
    func hang(reopen: Bool) { reopenHangs = reopen }
    func answerReopen(_ answer: Result<Void, any Error>) {
        guard let gate = reopenGate else {
            reopenAnswer = answer
            return
        }
        reopenGate = nil
        gate.resume(returning: answer)
    }
    /// The person closed the tab in the browser.
    func closeInBrowser(_ tab: BrowserTab) { list.removeAll { $0.url == tab.url } }
    /// Runs on the main actor inside every close and reopen, while the page waits for it.
    func observe(_ body: @escaping @MainActor @Sendable () -> Void) { observer = body }

    func access(bundleID: String) async -> BrowserTabsAccess {
        calls.append("access \(bundleID)")
        return accessAnswer
    }

    func requestAccess(bundleID: String) async -> BrowserTabsAccess {
        calls.append("request \(bundleID)")
        accessAnswer = requestAnswer
        return requestAnswer
    }

    func tabs(kind: FfiBrowserKind, bundleID: String) async throws -> [BrowserTab] {
        calls.append("tabs \(kind)")
        if tabsHang { try? await Task.sleep(for: .seconds(30)) }
        return shown
    }

    /// What a list read answers: Safari numbers each window's tabs from 1, as they stand now.
    private var shown: [BrowserTab] {
        guard places else { return list }
        return list.enumerated().map { index, tab in
            guard case .place(let window, _) = tab.address else { return tab }
            return BrowserTab(address: .place(window: window, index: index + 1), title: tab.title, url: tab.url)
        }
    }

    func close(_ tab: BrowserTab, kind: FfiBrowserKind, bundleID: String) async throws -> Bool {
        if let observer { await observer() }
        if closeHangs {
            let answer = await closeAnswered()
            guard try answer.get() else { return false }
        }
        if let closeError { throw closeError }
        guard closeResult else { return false }
        let now = shown
        let index: Int?
        switch tab.address {
        case .id(let id):
            index = now.firstIndex { $0.address == .id(id) }
            if index != nil { closed.append("\(kind) \(id)") }
        case .place(_, let place):
            // Safari's check: the address at that place, compared with case.
            index = place <= now.count && now[place - 1].url == tab.url ? place - 1 : nil
            if let index { closed.append("\(kind) \(now[index].title)") }
        }
        guard let index else { return false }
        list.remove(at: index)
        return true
    }

    /// A hanging close's answer: the one already given, else the next `answerClose`.
    private func closeAnswered() async -> Result<Bool, any Error> {
        if let early = closeAnswer {
            closeAnswer = nil
            return early
        }
        return await withCheckedContinuation { closeGate = $0 }
    }

    func reopen(_ url: String, bundleID: String) async throws {
        if let observer { await observer() }
        if reopenHangs { try await reopenAnswered().get() }
        if reopenFails { throw BrowserTabsError.failed("fixture") }
        reopened.append("\(bundleID) \(url)")
    }

    /// A hanging reopen's answer: the one already given, else the next `answerReopen`.
    private func reopenAnswered() async -> Result<Void, any Error> {
        if let early = reopenAnswer {
            reopenAnswer = nil
            return early
        }
        return await withCheckedContinuation { reopenGate = $0 }
    }
}

/// A deadline a check passes by hand: it never passes on its own, so no check races the clock. `pass()` ends the wait of every call
/// waiting on it, as time passing would, and returns once one of them was still waiting; with none waiting yet, it waits for the next
/// call to start and ends that one's wait.
final class HandDeadline: Sendable {
    private struct Waits {
        /// Each started call's way to end its wait; it says whether the call was still waiting.
        var calls: [@Sendable () -> Bool] = []
        /// Checks in `pass()` waiting for a call to start.
        var passes: [CheckedContinuation<Void, Never>] = []
    }

    private let waits = OSAllocatedUnfairLock(initialState: Waits())

    var deadline: BrowserTabsDeadline {
        BrowserTabsDeadline { [waits] end in
            waits.withLock { now in
                if now.passes.isEmpty {
                    now.calls.append(end)
                } else if end() {
                    now.passes.removeFirst().resume()
                }
            }
        }
    }

    func pass() async {
        await withCheckedContinuation { (passed: CheckedContinuation<Void, Never>) in
            waits.withLock { now in
                var ended = false
                for end in now.calls { ended = end() || ended }
                now.calls = []
                if ended { passed.resume() } else { now.passes.append(passed) }
            }
        }
    }
}
