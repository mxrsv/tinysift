import Foundation
import Observation
import TinyEngine

// Put Back for Smart Clean (spec 2026-12-25-smart-clean-put-back): what a run moved to the Trash goes back to where it was, one item or all
// of them, right after the run or days later. Core keeps each run's moves (30 days on disk) and does the work; Swift names a run and its
// items by ID. Logic only.
//
// Public API
//   SmartCleanPutBackSwitch          on in development and canary builds only
//   PutBackState                     each run's list as core last gave it, and the presses
//   SmartCleanPutBack                what a run's list changes on its Result sheet and on Smart Clean's tile
//   PastCleans                       the Review sheet's line on what past cleans left in the Trash
//   BoardPutBack.make(run:kept:deleted:), make(past:kept:hidden:now:)   the Moved to the Trash sheet, of one run or of all of them
//   BoardPutBack.naming(_:in:)       Empty Trash's confirmation says what it ends
//   AppState.openPutBack(), openPastPutBack(), readPutBack(), smartCleanPutBack, pastCleans

/// Whether Smart Clean offers Put Back: on in development and canary builds, where the Develop menu turns it off and on; off in a release
/// until the owner says it is on. Checks set `override`.
enum SmartCleanPutBackSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.smartCleanPutBack) }
}

@MainActor @Observable
final class PutBackState {
    /// What each run left in the Trash, as last read, by the run's ID.
    private(set) var runs: [String: FfiPutBackRun] = [:]
    /// Why the last press left an item in the Trash, by run and item, until the list is opened again.
    private(set) var kept: [String: [String: FfiPutBackOutcome]] = [:]
    /// Smart Clean's runs with something that may still be in the Trash, newest first, by ID.
    private(set) var past: [String] = []
    /// The runs the open list of past cleans shows, and what of each was gone or back when it opened: rows never move under the pointer.
    private(set) var shown: [String] = []
    private(set) var hidden: [String: Set<String>] = [:]
    /// A press holds core's gate and the shared action guard.
    private(set) var isWorking = false
    /// Goes up when the open list should look for its items again.
    private(set) var looks = 0

    @ObservationIgnored private let engine: any CleanEngine
    @ObservationIgnored private let actions: ActionState
    /// Counts the presses: a list read before one ended is older than what it returned.
    @ObservationIgnored private var presses = 0
    /// Counts the reads as they start: an older one that ends last never replaces what a newer one found.
    @ObservationIgnored private var reads = 0
    @ObservationIgnored private var newest: [String: Int] = [:]
    @ObservationIgnored private var newestPast = 0
    /// TinySift is the app in front.
    @ObservationIgnored var isFront: @MainActor () -> Bool = { true }
    /// Told the paths a press put back, so every tool's list shows them again. Set by `AppState`.
    @ObservationIgnored var returnedPaths: ([String]) -> Void = { _ in }
    /// The next look comes right after a press: what macOS refused in it stays said.
    @ObservationIgnored private var keepsRefusals = false
    /// The last press ended behind another app, so the person has not seen its answer.
    @ObservationIgnored private var endedAway = false
    /// A press dropped a look, or the person came back while it ran: looked for once it ends.
    @ObservationIgnored private var isLookDue = false
    @ObservationIgnored private var looking = 0
    /// What core was last told about keeping runs on disk.
    @ObservationIgnored private var keeps = false
    @ObservationIgnored private var isTelling = false

    init(engine: any CleanEngine, actions: ActionState) {
        self.engine = engine
        self.actions = actions
    }

    /// The person is back in TinySift, from Finder with its Trash window perhaps: the open list looks for its items again.
    func cameBack() {
        guard !isWorking else {
            isLookDue = true
            return
        }
        lookAgain(keepsRefusals: endedAway)
        endedAway = false
    }

    private func lookAgain(keepsRefusals: Bool) {
        self.keepsRefusals = keepsRefusals
        looks += 1
    }

    /// The open list's look: its run's items, or with nil every past clean it shows. False when core does not know the run.
    func look(at runID: String?) async -> Bool {
        let retries = !keepsRefusals
        let before = presses
        if isWorking { isLookDue = true }
        looking += 1
        defer { looking -= 1 }
        guard let runID else {
            // A press ends this look: the runs after it would lose what macOS just refused. The one due after the press reads them all.
            for run in shown where presses == before && !isWorking { await read(run, retries: retries) }
            return true
        }
        return await read(runID, retries: retries)
    }

    /// Looks for the run's items in the Trash again. False when core does not know the run. `retries` false: right after a press, whose
    /// refusals were not seen yet.
    @discardableResult
    func read(_ runID: String, retries: Bool = true) async -> Bool {
        let before = presses
        reads += 1
        let turn = reads
        let run = await engine.cleanPutBackRun(runID)
        guard presses == before, !isWorking, turn > newest[runID, default: 0] else { return runs[runID] != nil }
        newest[runID] = turn
        runs[runID] = run
        // The person may be back from Full Disk Access: a refusal by macOS is tried again, not repeated.
        if retries {
            kept[runID] = kept[runID]?.filter { if case .noPermission = $0.value { false } else { true } }
        }
        return runs[runID] != nil
    }

    /// The list opens: what stayed in the Trash can be tried again.
    func opened(_ runID: String) { kept[runID] = nil }

    /// Smart Clean's runs are kept for a later launch while the switch is on. Turned off, core also empties the file; a launch with it off
    /// leaves the file alone, since another TinySift of this account may be the one that keeps it.
    func followSwitch() async {
        guard !isTelling else { return }
        isTelling = true
        defer { isTelling = false }
        // One call at a time: two quick flips reach core in their order.
        while SmartCleanPutBackSwitch.isOn != keeps {
            keeps.toggle()
            await engine.cleanKeepPutBack(keeps)
        }
    }

    /// Looks for every past clean's items in the Trash again.
    func readPast() async {
        let before = presses
        reads += 1
        let turn = reads
        let read = await engine.cleanPutBackRuns()
        guard presses == before, !isWorking, turn > newestPast else { return }
        newestPast = turn
        for run in read where turn > newest[run.runId, default: 0] {
            newest[run.runId] = turn
            runs[run.runId] = run
        }
        past = read.map(\.runId)
    }

    /// The list of past cleans opens on what is there now, and keeps those rows until it opens again.
    func openedPast() {
        shown = past
        hidden = [:]
        for run in shown.compactMap({ runs[$0] }) {
            opened(run.runId)
            hidden[run.runId] = Set(run.items.filter { $0.state == .gone || $0.state == .putBack }.map(\.itemId))
        }
    }

    /// How many items of past cleans are in the Trash now; 0 with the switch off.
    func offeredNow() async -> Int {
        guard SmartCleanPutBackSwitch.isOn else { return 0 }
        return await engine.cleanPutBackRuns().reduce(0) { $0 + $1.items.count { $0.state == .inTrash } }
    }

    /// Puts items of a run back. Nothing is asked first: core replaces and deletes nothing. A press while anything else runs is refused by
    /// the shared guard, which says so.
    @discardableResult
    func putBack(_ itemIDs: [String], of runID: String) -> Task<Void, Never>? {
        guard !isWorking, !itemIDs.isEmpty else { return nil }
        let marker = UUID()
        guard actions.beginTracked(marker, summary: "Put \(CleanCopy.items(itemIDs.count)) back from the Trash") else { return nil }
        isWorking = true
        if looking > 0 { isLookDue = true }
        let engine = engine
        return Task {
            defer {
                presses += 1
                isWorking = false
                actions.endTracked(marker)
                endedAway = !isFront()
                if isLookDue {
                    isLookDue = false
                    lookAgain(keepsRefusals: true)
                }
            }
            do {
                let report = try await engine.cleanPutBack(runID, items: itemIDs)
                runs[runID] = report.run
                let back = Set(report.results.filter { $0.outcome == .putBack }.map(\.itemId))
                returnedPaths(report.run.items.filter { back.contains($0.itemId) }.map(\.path))
                for result in report.results { kept[runID, default: [:]][result.itemId] = result.outcome == .putBack ? nil : result.outcome }
            } catch {
                actions.post(ActionNotice(tone: .warning, text: Self.refusal(error)))
            }
        }
    }

    /// The whole press was refused: nothing moved.
    static func refusal(_ error: any Error) -> String {
        if let error = error as? FfiError, case .Busy = error { return "TinySift is busy with something else. Nothing was put back; try again when it ends." }
        return "Nothing was put back. Look in the Trash for your items."
    }
}

/// What a run's Put Back list changes on its Result sheet: its button, the line under the figures, and the size the Trash still holds.
struct SmartCleanPutBack: Equatable {
    /// Discovery-time sizes, as the run's own figure adds them.
    var putBackBytes: UInt64 = 0
    /// Emptied, or taken out by hand.
    var goneBytes: UInt64 = 0
    /// The list has something to do or to explain: an item still there, one it cannot see, or one that changed there.
    var offers = true

    /// What of the run's moves is no longer in the Trash.
    var leftTheTrash: UInt64 { putBackBytes.saturatingAdd(goneBytes) }

    var line: String? { putBackBytes > 0 ? "\(CleanCopy.bytes(putBackBytes)) of it put back" : nil }

    /// `run` nil: not read yet, and the run moved something it can put back.
    static func make(_ run: FfiPutBackRun?) -> SmartCleanPutBack {
        guard let run else { return SmartCleanPutBack() }
        func bytes(_ state: FfiPutBackState) -> UInt64 {
            run.items.filter { $0.state == state }.reduce(UInt64(0)) { $0.saturatingAdd($1.sizeBytes) }
        }
        return SmartCleanPutBack(putBackBytes: bytes(.putBack), goneBytes: bytes(.gone),
                                 offers: run.items.contains { $0.state != .putBack && $0.state != .gone })
    }
}

/// The Review sheet's `In the Trash from past cleans` line: `6 items · 7.0 GB`.
struct PastCleans: Equatable {
    static let title = "In the Trash from past cleans"
    let detail: String

    /// Nil with nothing left to put back. An item macOS does not let TinySift see still counts: the list says why.
    static func make(_ runs: [FfiPutBackRun]) -> PastCleans? {
        let left = runs.flatMap(\.items).filter { $0.state == .inTrash || $0.state == .unreadable }
        guard !left.isEmpty else { return nil }
        let bytes = left.reduce(UInt64(0)) { $0.saturatingAdd($1.sizeBytes) }
        return PastCleans(detail: bytes > 0 ? "\(CleanCopy.items(left.count)) · \(CleanCopy.bytes(bytes))" : CleanCopy.items(left.count))
    }
}

/// The Moved to the Trash sheet: one row per item, largest first, and what cannot come back.
struct BoardPutBack: Equatable {
    static let title = "Moved to the Trash"
    static let button = "Put Back"
    static let allButton = "Put All Back"
    static let done = "Put back"
    static let notDone = "Not put back."
    static let gone = "No longer in the Trash"
    static let nothingLeft = "Nothing left to put back"
    static let refused = "macOS doesn’t let TinySift reach some of these items."

    enum Standing: Equatable {
        case inTrash, putBack, gone
        /// The last press left it in the Trash. `retry`: the same press can work later, so the button stays.
        case kept(reason: String, retry: Bool)
    }

    struct Row: Equatable, Identifiable {
        let id: String
        let name: String
        /// `~/Downloads`.
        let folder: String
        let bytes: UInt64
        let size: String
        let standing: Standing

        var offers: Bool {
            switch standing {
            case .inTrash, .kept(_, retry: true): true
            case .putBack, .gone, .kept(_, retry: false): false
            }
        }

        /// The row for VoiceOver; its button is an element of its own.
        var spoken: String {
            let end: String? = switch standing {
            case .inTrash: nil
            case .putBack: BoardPutBack.done
            case .gone: BoardPutBack.gone
            case .kept(let reason, _): "\(BoardPutBack.notDone) \(reason)"
            }
            return [name, folder, size, end].compactMap { $0 }.joined(separator: ", ")
        }
    }

    /// One run's rows. Items are named within their run.
    struct Section: Equatable, Identifiable {
        /// The run's ID.
        let id: String
        /// `Today, 10:24`; nil when the sheet shows one run alone.
        let title: String?
        let rows: [Row]

        /// What Put All Back takes. One item has its own button.
        var all: [String] {
            let offered = rows.filter(\.offers).map(\.id)
            return offered.count > 1 ? offered : []
        }
    }

    /// `3 items · 3.9 GB`: what is still in the Trash.
    let subtitle: String
    let sections: [Section]
    /// `12.4 GB was deleted for good and can’t be put back.`; nil when the run deleted nothing.
    let deleted: String?
    /// macOS refused the Trash or a folder: the Full Disk Access guide can help.
    let needsAccess: Bool

    var rows: [Row] { sections.flatMap(\.rows) }
    /// The one run's Put All Back, in the foot; with several runs each has its own.
    var all: [String] { sections.count == 1 && sections[0].title == nil ? sections[0].all : [] }

    /// `deleted`: the run's freed figure, when it freed something.
    static func make(run: FfiPutBackRun, kept: [String: FfiPutBackOutcome], deleted: String?, home: String = NSHomeDirectory()) -> BoardPutBack {
        make([(run, nil)], kept: [run.runId: kept], deleted: deleted, home: home)
    }

    /// Every past clean's, newest first, without the items `hidden` names by run: those had left the Trash before the list opened.
    static func make(past: [FfiPutBackRun], kept: [String: [String: FfiPutBackOutcome]], hidden: [String: Set<String>] = [:], now: Date,
                     home: String = NSHomeDirectory(), calendar: Calendar = .current) -> BoardPutBack {
        let runs = past.map { run in
            var run = run
            run.items.removeAll { hidden[run.runId]?.contains($0.itemId) == true }
            return run
        }
        return make(runs.filter { !$0.items.isEmpty }.map { ($0, moment($0, now: now, calendar: calendar)) }, kept: kept, deleted: nil, home: home)
    }

    /// `Today, 10:24`.
    static func moment(_ run: FfiPutBackRun, now: Date, calendar: Calendar) -> String {
        let at = Date(timeIntervalSince1970: TimeInterval(run.at))
        return "\(CleanHistory.day(at, now: now, calendar: calendar)), \(at.formatted(date: .omitted, time: .shortened))"
    }

    private static func make(_ runs: [(run: FfiPutBackRun, title: String?)], kept: [String: [String: FfiPutBackOutcome]], deleted: String?,
                             home: String) -> BoardPutBack {
        var left: [FfiPutBackItem] = []
        var needsAccess = false
        let sections = runs.map { run, title in
            let kept = kept[run.runId] ?? [:]
            // By size then path, neither of which a press changes: the rows keep their places.
            let items = run.items.sorted { $0.sizeBytes != $1.sizeBytes ? $0.sizeBytes > $1.sizeBytes : $0.path < $1.path }
            let there = items.filter { $0.state == .inTrash || $0.state == .unreadable }
            left += there
            needsAccess = needsAccess || there.contains { item in
                if case .noPermission = kept[item.itemId] { return true }
                return item.state == .unreadable
            }
            return Section(id: run.runId, title: title, rows: items.map { item in
                Row(id: item.itemId, name: (item.path as NSString).lastPathComponent,
                    folder: CleanReviewPresentation.abbreviate((item.path as NSString).deletingLastPathComponent, home: home),
                    bytes: item.sizeBytes, size: CleanCopy.bytes(item.sizeBytes), standing: standing(item.state, kept: kept[item.itemId]))
            })
        }
        let bytes = left.reduce(UInt64(0)) { $0.saturatingAdd($1.sizeBytes) }
        return BoardPutBack(subtitle: left.isEmpty ? nothingLeft : "\(CleanCopy.items(left.count)) · \(CleanCopy.bytes(bytes))", sections: sections,
                            deleted: deleted.map { "\($0.prefix(1).uppercased())\($0.dropFirst()) was deleted for good and can’t be put back." },
                            needsAccess: needsAccess)
    }

    /// `copy`, an Empty Trash confirmation, with what it ends: `offered` items of past cleans are in the Trash. Its boxes of names stay.
    static func naming(_ offered: Int, in copy: ConfirmationCopy) -> ConfirmationCopy {
        guard offered > 0 else { return copy }
        var copy = copy
        let end = offered == 1 ? "1 item from a past clean is in the Trash. TinySift can’t put it back after this."
            : "\(CleanCopy.items(offered)) from past cleans are in the Trash. TinySift can’t put them back after this."
        copy.message += " \(end)"
        return copy
    }

    private static func standing(_ state: FfiPutBackState, kept: FfiPutBackOutcome?) -> Standing {
        switch state {
        case .putBack: .putBack
        case .gone: .gone
        case .replaced: standing(FfiPutBackOutcome.replaced)
        case .inTrash, .unreadable: kept.map(standing) ?? .inTrash
        }
    }

    private static func standing(_ outcome: FfiPutBackOutcome) -> Standing {
        switch outcome {
        case .putBack: .putBack
        case .notInTrash: .gone
        case .originalExists: .kept(reason: "A new one is in its place, so the old one stays in the Trash.", retry: false)
        case .folderMissing: .kept(reason: "Its folder is gone, so it stays in the Trash.", retry: false)
        case .replaced: .kept(reason: "It changed in the Trash, or something else has its name there.", retry: false)
        case .appRunning(let app): .kept(reason: "Quit \(app) first. It stays in the Trash until then.", retry: true)
        case .noPermission: .kept(reason: "macOS didn’t allow it. It stays in the Trash.", retry: true)
        case .failed: .kept(reason: "It could not be moved. It stays in the Trash.", retry: true)
        }
    }
}

extension AppState {
    /// What the last run's moves are now; nil with the switch off, and for a run with nothing to put back.
    var smartCleanPutBack: SmartCleanPutBack? {
        guard SmartCleanPutBackSwitch.isOn, let run = clean.report?.putBackRun else { return nil }
        return .make(putBack.runs[run])
    }

    /// Looks for the last run's items in the Trash again.
    func readPutBack() async {
        guard SmartCleanPutBackSwitch.isOn, let run = clean.report?.putBackRun else { return }
        await putBack.read(run)
    }

    /// The Result sheet's Put Back…: the list takes its place, with Back.
    func openPutBack() {
        guard SmartCleanPutBackSwitch.isOn, let run = clean.report?.putBackRun else { return }
        putBack.opened(run)
        boardFollow(.putBack(run: run))
    }

    /// The Review sheet's line; nil with the switch off or nothing left.
    var pastCleans: PastCleans? {
        guard SmartCleanPutBackSwitch.isOn else { return nil }
        return .make(putBack.past.compactMap { putBack.runs[$0] })
    }

    func readPastCleans() async {
        guard SmartCleanPutBackSwitch.isOn else { return }
        await putBack.readPast()
    }

    /// The Review sheet's Put Back…: every past clean's list, in that sheet's place, with Back.
    func openPastPutBack() {
        guard SmartCleanPutBackSwitch.isOn else { return }
        putBack.openedPast()
        boardFollow(.putBack(run: nil))
    }

    /// The Moved to the Trash sheet of every past clean, as it opened.
    func boardPastPutBack(now: Date) -> BoardPutBack {
        .make(past: putBack.shown.compactMap { putBack.runs[$0] }, kept: putBack.kept, hidden: putBack.hidden, now: now)
    }

    /// The Moved to the Trash sheet for `run`; nil until core has said what it holds.
    func boardPutBack(_ run: String) -> BoardPutBack? {
        guard let list = putBack.runs[run] else { return nil }
        // What was deleted is said only beside the run that deleted it.
        let done = clean.report?.putBackRun == run ? SmartCleanRefreshDone.make(clean: clean) : nil
        return .make(run: list, kept: putBack.kept[run] ?? [:], deleted: done.flatMap { $0.freedBytes > 0 ? $0.freedText : nil })
    }
}
