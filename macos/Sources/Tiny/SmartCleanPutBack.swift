import Foundation
import Observation
import TinyEngine

// Put Back for Smart Clean (spec 2026-12-25-smart-clean-put-back, step 1): what a run moved to the Trash goes back to where it was, one
// item or all of them. Core keeps each run's moves and does the work; Swift names a run and its items by ID. Logic only.
//
// Public API
//   SmartCleanPutBackSwitch          on in development and canary builds only
//   PutBackState                     each run's list as core last gave it, and the presses
//   SmartCleanPutBack                what a run's list changes on its Result sheet and on Smart Clean's tile
//   BoardPutBack.make(run:kept:deleted:)   the Moved to the Trash sheet
//   AppState.openPutBack(), readPutBack(), smartCleanPutBack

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
    /// A press holds core's gate and the shared action guard.
    private(set) var isWorking = false

    @ObservationIgnored private let engine: any CleanEngine
    @ObservationIgnored private let actions: ActionState
    /// Counts the presses: a list read before one ended is older than what it returned.
    @ObservationIgnored private var presses = 0

    init(engine: any CleanEngine, actions: ActionState) {
        self.engine = engine
        self.actions = actions
    }

    /// Looks for the run's items in the Trash again. False when core does not know the run.
    @discardableResult
    func read(_ runID: String) async -> Bool {
        let before = presses
        let run = await engine.cleanPutBackRun(runID)
        guard presses == before, !isWorking else { return runs[runID] != nil }
        runs[runID] = run
        // The person may be back from Full Disk Access: a refusal by macOS is tried again, not repeated.
        kept[runID] = kept[runID]?.filter { if case .noPermission = $0.value { false } else { true } }
        return runs[runID] != nil
    }

    /// The list opens: what stayed in the Trash can be tried again.
    func opened(_ runID: String) { kept[runID] = nil }

    /// Puts items of a run back. Nothing is asked first: core replaces and deletes nothing. A press while anything else runs is refused by
    /// the shared guard, which says so.
    @discardableResult
    func putBack(_ itemIDs: [String], of runID: String) -> Task<Void, Never>? {
        guard !isWorking, !itemIDs.isEmpty else { return nil }
        let marker = UUID()
        guard actions.beginTracked(marker, summary: "Put \(CleanCopy.items(itemIDs.count)) back from the Trash") else { return nil }
        isWorking = true
        let engine = engine
        return Task {
            defer {
                presses += 1
                isWorking = false
                actions.endTracked(marker)
            }
            do {
                let report = try await engine.cleanPutBack(runID, items: itemIDs)
                runs[runID] = report.run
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

    /// `3 items · 3.9 GB`: what is still in the Trash.
    let subtitle: String
    let rows: [Row]
    /// `12.4 GB was deleted for good and can’t be put back.`; nil when the run deleted nothing.
    let deleted: String?
    /// macOS refused the Trash or a folder: the Full Disk Access guide can help.
    let needsAccess: Bool

    /// What Put All Back takes. One item has its own button.
    var all: [String] {
        let offered = rows.filter(\.offers).map(\.id)
        return offered.count > 1 ? offered : []
    }

    /// `deleted`: the run's freed figure, when it freed something.
    static func make(run: FfiPutBackRun, kept: [String: FfiPutBackOutcome], deleted: String?, home: String = NSHomeDirectory()) -> BoardPutBack {
        // By size then path, neither of which a press changes: the rows keep their places.
        let items = run.items.sorted { $0.sizeBytes != $1.sizeBytes ? $0.sizeBytes > $1.sizeBytes : $0.path < $1.path }
        let rows = items.map { item in
            Row(id: item.itemId, name: (item.path as NSString).lastPathComponent,
                folder: CleanReviewPresentation.abbreviate((item.path as NSString).deletingLastPathComponent, home: home),
                bytes: item.sizeBytes, size: CleanCopy.bytes(item.sizeBytes), standing: standing(item.state, kept: kept[item.itemId]))
        }
        let left = items.filter { $0.state == .inTrash || $0.state == .unreadable }
        let bytes = left.reduce(UInt64(0)) { $0.saturatingAdd($1.sizeBytes) }
        let refused = left.contains { if case .noPermission = kept[$0.itemId] { true } else { false } }
        return BoardPutBack(subtitle: left.isEmpty ? nothingLeft : "\(CleanCopy.items(left.count)) · \(CleanCopy.bytes(bytes))", rows: rows,
                            deleted: deleted.map { "\($0.prefix(1).uppercased())\($0.dropFirst()) was deleted for good and can’t be put back." },
                            needsAccess: refused || left.contains { $0.state == .unreadable })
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

    /// The Moved to the Trash sheet for `run`; nil until core has said what it holds.
    func boardPutBack(_ run: String) -> BoardPutBack? {
        guard let list = putBack.runs[run] else { return nil }
        // What was deleted is said only beside the run that deleted it.
        let done = clean.report?.putBackRun == run ? SmartCleanRefreshDone.make(clean: clean) : nil
        return .make(run: list, kept: putBack.kept[run] ?? [:], deleted: done.flatMap { $0.freedBytes > 0 ? $0.freedText : nil })
    }
}
