import Foundation
import Observation
import TinyEngine

// The board's Trash tile (spec 2026-12-13-widget-board, D273 to D276): what the Trash holds, read without a scan, beside the Disk it frees
// into. Logic only: `BoardSystem` derives the tile and `BoardTile` draws it.
//
// Public API
//   TrashTileState                   the last reading of the Trash, and an Empty Trash pressed on the tile
//   TrashTileState.read()            reads it again, one walk at a time; the last figure stays meanwhile
//   BoardTrash.tile(_:busy:)         the tile for a reading
//   AppState.boardEmptyTrashTile()   the tile's click: the Trash row's own preview and red confirmation

/// What the home's Trash holds, kept for the tile. Read-only: emptying goes through `CleanState`, which scans the Trash again first.
@MainActor @Observable
final class TrashTileState {
    enum Phase: Equatable {
        /// Not read yet this session.
        case reading
        /// `items` counts the top-level entries; 0 is an empty Trash.
        case holds(bytes: UInt64, items: UInt64, mark: CleanSizeMark)
        /// macOS refuses the folder without Full Disk Access.
        case needsAccess
        case unreadable
    }

    /// An Empty Trash pressed on the tile: the Trash is read for its confirmation, then Finder empties it.
    enum Press: Equatable { case none, asking, emptying }

    private(set) var phase: Phase = .reading
    var press: Press = .none
    /// What Smart Clean's tile said its last Clean did when Empty Trash was pressed, kept over that run's own report. `run` is the
    /// report it stands for: the Clean's, then the Empty Trash's.
    @ObservationIgnored var carried: (freed: BoardFreed, run: UUID?)?

    /// The Trash was seen empty since Smart Clean last moved something there, so what it moved is gone whatever the Trash holds later.
    private(set) var movedIsGone = false
    @ObservationIgnored private var moves = 0

    @ObservationIgnored private let engine: any StorageEngine
    @ObservationIgnored private var walk: Task<Void, Never>?
    @ObservationIgnored private var again = false

    init(engine: any StorageEngine) { self.engine = engine }

    /// Nothing in it, as last read.
    var isEmpty: Bool { if case .holds(_, 0, _) = phase { true } else { false } }

    /// Smart Clean just moved something here: a reading begun before it says nothing about it.
    func smartCleanMoved() {
        moves += 1
        movedIsGone = false
    }

    /// Reads the Trash now. A press while one walk runs reads once more after it, since that walk may have passed what changed.
    @discardableResult
    func read() -> Task<Void, Never> {
        if let walk {
            again = true
            return walk
        }
        let task = Task {
            repeat {
                again = false
                let before = moves
                phase = Self.phase(await engine.trashReading())
                if isEmpty, before == moves { movedIsGone = true }
            } while again
            walk = nil
        }
        walk = task
        return task
    }

    static func phase(_ reading: FfiTrashReading) -> Phase {
        switch reading {
        case let .holds(bytes, items, isUpperBound, incomplete):
            // Nothing listed and something unread is not known to be empty.
            items == 0 && incomplete ? .unreadable
                : .holds(bytes: bytes, items: items, mark: CleanSizeMark(unreadable: incomplete, upperBound: isUpperBound))
        case .needsAccess: .needsAccess
        case .unreadable: .unreadable
        }
    }
}

enum BoardTrash {
    static let id = "trash"
    static let label = "Trash"
    static let clickToEmpty = "click to empty"
    static let reading = "Reading…"
    static let emptying = "Emptying…"
    static let empty = "Empty"
    static let needsAccess = "Needs access"

    /// Its size over `click to empty`, or a count where nothing in it takes space. Empty and refused are doors (D251): no figure, never `0 KB`.
    /// `last`: what it held when last read, gray until this launch's first reading is in; an empty one is read again at once.
    static func tile(_ phase: TrashTileState.Phase, press: TrashTileState.Press = .none, last: LaunchMemory.Trash? = nil) -> BoardTileContent {
        var tile = BoardTileContent(id: id, label: label, glyph: .symbol("trash"), width: .one, state: .neverScanned)
        switch phase {
        case .reading:
            tile.state = .scanning
            tile.caption = reading
            if let last, last.bytes > 0 {
                tile.describeSize(last.bytes, mark: last.mark)
                tile.state = .rescanning(BoardFigure.written(last.bytes, mark: last.mark, width: tile.width))
            }
        case .holds(_, 0, _):
            tile.caption = empty
        case let .holds(bytes, items, mark):
            let figure = bytes > 0 ? BoardFigure.written(bytes, mark: mark, width: tile.width) : "\(items)"
            if bytes > 0 { tile.describeSize(bytes, mark: mark) }
            if press == .none {
                tile.state = .value(figure)
                tile.caption = bytes > 0 ? clickToEmpty : items == 1 ? "item" : "items"
                tile.target = .emptyTrash
            } else {
                tile.state = .rescanning(figure)
                tile.caption = press == .asking ? reading : emptying
            }
        case .needsAccess:
            tile.caption = needsAccess
            tile.target = .trashAccess
        case .unreadable:
            tile.state = .unavailable
        }
        return tile
    }
}

extension AppState {
    /// What Smart Clean's tile says its last Clean did. An Empty Trash pressed on the Trash tile is a run of its own: what the Clean before
    /// it freed stays on the tile, and a Clean that only moved things to the Trash then says what emptying it freed.
    var boardFreed: BoardFreed? {
        var own = BoardFreed.of(clean)
        // `carried` was read with what went back already taken off.
        if let left = smartCleanPutBack?.leftTheTrash, let moved = own?.moved { own?.moved = moved - min(left, moved) }
        let carried = trash.carried.flatMap { trash.press == .emptying || ($0.run != nil && $0.run == clean.reportRun) ? $0.freed : nil }
        guard var freed = own ?? carried else { return nil }
        if trash.movedIsGone { freed.moved = 0 }
        return freed.bytes > 0 || freed.moved > 0 ? freed : nil
    }

    /// The Trash tile's click. Nothing is emptied before the red confirmation, which names what goes; opening a sheet meanwhile drops it.
    /// `present` replaces the dialog in checks.
    func boardEmptyTrashTile(present: TrashDialog? = nil) {
        guard trash.press == .none else { return }
        if let held = emptyTrashHeld {
            actions.post(ActionNotice(tone: .info, text: held))
            return
        }
        let earlier = clean.reportRun
        // A second press keeps what the first carried.
        trash.carried = boardFreed.map { (freed: $0, run: clean.reportRun) }
        trash.press = .asking
        LargeFilesTrash.empty(clean: clean, navigation: cleanNavigation, ask: boardCleanAsk(), confirm: present,
                              read: { [weak self] in
                                  self?.trash.press = .none
                                  // The scan may have found it emptied, or changed, since the tile read it.
                                  self?.trash.read()
                              },
                              started: { [weak self] in self?.trash.press = .emptying },
                              unasked: { [weak self] in self?.sayTrashNotAsked() },
                              finished: { [weak self] in self?.trashTileEmptied(earlier: earlier) })
    }

    private func trashTileEmptied(earlier: UUID?) {
        trash.press = .none
        // Only this run's report counts: a run that never started leaves an earlier one readable.
        let ran = clean.reportRun != nil && clean.reportRun != earlier
        if ran { trash.carried?.run = clean.reportRun }
        switch LargeFilesTrash.outcome(ran: ran, report: clean.report) {
        case .refused:
            permissions.noteAutomationDenied()
            actions.post(ActionNotice(tone: .warning, text: PermissionCopy.trashNotEmptied))
        case .emptied:
            guard let report = clean.report else { return }
            // What the Clean had moved is free now; what was in the Trash before it is not the Clean's.
            if let freed = trash.carried?.freed {
                let now = min(freed.moved, report.bytesFreed)
                trash.carried?.freed = BoardFreed(bytes: freed.bytes.saturatingAdd(now),
                                                  mark: now > 0 && report.bytesFreedIsUpperBound ? .combined([freed.mark, .upTo]) : freed.mark)
            }
            sayTrashFreed(report, place: nil)
        case .notEmptied:
            sayTrashNotEmptied(ran: ran)
        }
    }
}
