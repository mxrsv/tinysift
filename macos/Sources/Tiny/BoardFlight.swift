import AppKit
import TinyEngine

// A clean that ends in front of the board shows where it went, once (spec 2026-12-13-widget-board, D277 to D279, D294): what was deleted for good
// flies from the cleaned tile to the Disk, what was moved flies to the Trash. Logic only: `BoardFlightLayer` draws it.
//
// Public API
//   BoardRemoval                    what a tool's run took, from which tile
//   BoardFlight.make(_:at:)         the flight for a removal; nil under `least`
//   BoardFlight.dots(at:)           where every dot is, as shares of its two tiles
//   AppState.boardRemoved(_:)       the runs' one way in: a flight over the open board, or a glow once the sheet over it closes
//   AppState.boardSheetReturns()    the sheet that stepped aside for a flight is back in view (D340)
//   AppState.boardReturned()        the person is back at the board: what ended while they were away plays now (D294)

/// What a run that ended took, and the tile it was started from.
struct BoardRemoval: Equatable, Sendable {
    let tile: String
    /// Deleted for good, so the disk has it back.
    var freed: UInt64 = 0
    var moved: UInt64 = 0
    /// Something in the run failed, was left out or stopped it: the open sheet says what, so it stays in view.
    var wentWrong = false
}

/// One flight's dots. Everything is fixed by its number, so a scene draws the same picture each time.
struct BoardFlight: Equatable, Identifiable {
    enum Kind: Equatable, Sendable { case freed, moved }

    struct Stream: Equatable {
        let kind: Kind
        let from: String
        let to: String
        let count: Int
        /// How high its path bends, in points.
        let lift: Double
    }

    /// One dot at one moment: where it left (`from`) and lands (`to`) as shares of the tiles' own rooms, how far along it is, and its look.
    struct Dot {
        let from: (x: Double, y: Double)
        let to: (x: Double, y: Double)
        let along: Double
        let lift: Double
        let opacity: Double
        let radius: Double
        /// 0 to 1: which of its kind's inks it takes.
        let shade: Double
    }

    let id: UUID
    var startedAt: Date
    var streams: [Stream]
    /// The sheet its clean ended under while the person was away: only that one steps aside on their return.
    var under: BoardSheet.Kind?

    /// A smaller part only changes the figures.
    static let least: UInt64 = 100_000_000
    /// The last dot lands.
    static let lasts: TimeInterval = 1.5
    /// The first dots land: the figures change and the tiles they reach light up.
    static let lands: TimeInterval = 0.6
    /// The Result sheet waits this long, so it never covers the flight.
    static let holds: TimeInterval = 2

    static func make(_ removal: BoardRemoval, at now: Date) -> BoardFlight? {
        var streams: [Stream] = []
        if removal.freed >= least { streams.append(Stream(kind: .freed, from: removal.tile, to: "disk", count: 380, lift: 75)) }
        // Not from the Trash to itself.
        if removal.moved >= least, removal.tile != BoardTrash.id {
            streams.append(Stream(kind: .moved, from: removal.tile, to: BoardTrash.id, count: 110, lift: 20))
        }
        return streams.isEmpty ? nil : BoardFlight(id: UUID(), startedAt: now, streams: streams)
    }

    /// The tiles it reaches.
    var reaches: Set<String> { Set(streams.map(\.to)) }

    /// `stream`'s dots in the air `elapsed` seconds in.
    static func dots(of stream: Stream, at elapsed: TimeInterval) -> [Dot] {
        guard elapsed > 0, elapsed < lasts else { return [] }
        var seed: UInt64 = stream.kind == .freed ? 7 : 11
        func next() -> Double {
            seed = seed * 16_807 % 2_147_483_647
            return Double(seed) / 2_147_483_647
        }
        return (0..<stream.count).compactMap { _ in
            let leaves = next() * 0.6, takes = 0.6 + next() * 0.3
            let from = (x: next(), y: next()), to = (x: next(), y: next())
            let lift = stream.lift * (0.5 + next() * 0.7)
            let radius = next() < 0.3 ? 1.6 : 1.1, shade = next()
            let share = (elapsed - leaves) / takes
            guard share > 0, share < 1 else { return nil }
            return Dot(from: from, to: to, along: share * share * (3 - 2 * share), lift: lift,
                       opacity: min(1, share * 6) * min(1, (1 - share) * 5), radius: radius, shade: shade)
        }
    }
}

/// Tiles that light up for a moment, as a flight lands or the sheet a clean ended under closes.
struct BoardGlow: Equatable, Identifiable {
    let id = UUID()
    let tiles: Set<String>
}

extension AppState {
    /// Nothing covers or edits the board, wherever the person is.
    private var boardUncovered: Bool { boardSheet == nil && onlyASheetCovers }

    private var onlyASheetCovers: Bool { screen == .overview && guidedCard == nil && !statsSearchOpen && !boardEditor.editing }

    /// The open sheet can step aside for a flight (D340): it alone covers the board, and nothing under way in it needs it in view.
    private var sheetMayStepAside: Bool {
        SheetStepsAsideSwitch.isOn && boardSheet != nil && onlyASheetCovers && permissions.sheet == nil && trash.press == .none
            && !boardCleanAsks.contains { $0.ask.isWaiting } && ConfirmDialog.isFree && !usesSheet()
    }

    /// The person looks at the tab a flight crosses, or could: the window is on screen, in front, and not on Settings, Apps or Monitor.
    private var atBoard: Bool { visible && isFront() && !settingsShowing && boardShowsClean }

    /// A run ended and its report is in (D277). In front of the board it flies once from its tile. An open sheet steps aside for the flight
    /// (D340); one that has to stay in view keeps it from flying, and the tiles it filled light up when that sheet closes. A clean takes
    /// long enough to go and do something else: one that ends while the window is covered, another app is in front or Settings shows keeps
    /// its flight for when the person is back (`boardReturned`). Reduce Motion shows none.
    func boardRemoved(_ removal: BoardRemoval) {
        guard !reducesMotion(), var flight = BoardFlight.make(removal, at: Date()) else { return }
        // A tile hidden in Edit Board has no place on the board to fly from or to.
        let hidden = boardEditor.arrangement.hidden
        // Nor has Applications a place on the Clean tab.
        flight.streams.removeAll {
            hidden.contains(BoardArrangement.key($0.from)) || hidden.contains(BoardArrangement.key($0.to))
                || BoardTabsSwitch.isOn && $0.from == BoardApps.applicationsID
        }
        guard !flight.streams.isEmpty else { return }
        guard boardUncovered else {
            guard boardSheet != nil else { return }
            guard !removal.wentWrong, boardShowsClean, sheetMayStepAside else {
                boardGlowWaits.formUnion(flight.reaches)
                return
            }
            if atBoard {
                stepAside(for: flight)
            } else {
                flight.under = boardSheet?.kind
                boardFlightWaits = flight
            }
            return
        }
        guard atBoard else {
            boardFlightWaits = flight
            return
        }
        play(flight)
    }

    /// The open sheet goes out of sight, the dots fly, and it is back where it was once they have landed (`play`).
    private func stepAside(for flight: BoardFlight) {
        // Out of sight already for an earlier flight: nothing to wait for.
        let fades = boardSheetAside ? .zero : boardFlightTimes.fades
        boardSheetAside = true
        play(flight, after: fades)
    }

    /// The sheet that stepped aside is in view again: the flight ended, the person clicked, or another sheet or none takes its place.
    func boardSheetReturns() {
        if boardSheetAside { boardSheetAside = false }
    }

    /// The window came back on screen, the app to the front or the board in place of Settings: a flight that waited plays, once the window
    /// has settled, and the Result sheet behind it opens after it. With the board covered by now it lights up its tiles as a sheet's end does.
    func boardReturned() {
        guard boardFlightWaits != nil, atBoard else { return }
        Task { [weak self] in
            guard let settles = self?.boardFlightTimes.settles else { return }
            try? await Task.sleep(for: settles)
            // Gone again meanwhile: it waits on. Both of a return's signals come here; the first takes it.
            guard let self, atBoard, let flight = boardFlightWaits else { return }
            boardFlightWaits = nil
            let mark = boardResultWaits
            boardResultWaits = nil
            if boardUncovered, !reducesMotion() {
                play(flight)
            } else if let sheet = boardSheet, sheet.kind == flight.under, !reducesMotion(), sheetMayStepAside {
                stepAside(for: flight)
            } else if boardSheet != nil {
                boardGlowWaits.formUnion(flight.reaches)
            }
            if let mark { showCleanEndAfterFlight(mark, overReview: flight.under == .review) }
        }
    }

    /// `delay`: what covers the tiles goes first. Its dots leave after it, and everything that waits for a flight waits from now.
    private func play(_ waited: BoardFlight, after delay: Duration = .zero) {
        var flight = waited
        flight.startedAt = Date().addingTimeInterval(delay / .seconds(1))
        boardFlight = flight
        boardFlightTask?.cancel()
        let times = boardFlightTimes
        boardFlightTask = Task { [weak self, flight] in
            try? await Task.sleep(for: delay + times.lands)
            guard let self, boardFlight?.id == flight.id else { return }
            boardGlow = BoardGlow(tiles: flight.reaches)
            readDiskAndTrash()
            try? await Task.sleep(for: times.rest)
            guard boardFlight?.id == flight.id else { return }
            boardFlight = nil
            if !boardResultFollows { boardSheetReturns() }
        }
    }

    /// Smart Clean's own run, or an Empty Trash from anywhere, which flies from the Trash.
    func boardRemoved(by report: FfiRemovalReport) {
        let emptied = report.results.filter { $0.outcome == .trashEmptied }.count
        if emptied > 0, emptied == report.results.count {
            boardRemoved(BoardRemoval(tile: BoardTrash.id, freed: report.bytesFreed, wentWrong: report.stopped != nil))
        } else if SmartCleanRefreshState.ranHere(clean) {
            if report.bytesMovedToTrash > 0 { trash.smartCleanMoved() }
            // An item that failed keeps no sheet: the Result sheet opens after the flight and says it.
            boardRemoved(BoardRemoval(tile: BoardClean.smartCleanID, freed: report.bytesFreed, moved: report.bytesMovedToTrash,
                                      wentWrong: report.stopped != nil))
        }
    }

    /// A clean that can free space runs, or its dots fly: the Disk tile waits for the landing, so the drop is seen whole.
    var holdsDiskFigure: Bool {
        boardFlight != nil || [clean, projects.clean, browsers.clean, smartCleanFolder?.clean].contains { $0?.phase == .executing }
    }

    /// A write ended: its figures change now, or as the dots land.
    func trackedWriteEnded() {
        if boardFlight == nil { readDiskAndTrash() }
    }

    private func readDiskAndTrash() {
        storage.refreshCapacity()
        trash.read()
    }

    /// The last sheet closed: what a clean filled under it lights up, once.
    func glowAfterSheet() {
        guard boardSheet == nil, !boardGlowWaits.isEmpty else { return }
        // One turn later: a Result sheet that waited for the disk sheet opens in its place, and covers the tiles too.
        Task { [weak self] in
            guard let self, boardSheet == nil, !boardGlowWaits.isEmpty else { return }
            boardGlow = BoardGlow(tiles: boardGlowWaits)
            boardGlowWaits = []
        }
    }
}

/// Whether an open sheet steps aside for a clean's dots: on in development and canary builds, where the Develop menu turns it off and on;
/// off in a release until the owner says it is on. Checks set `override`.
enum SheetStepsAsideSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.sheetStepsAside) }
}

enum SheetStepsAside {
    /// The person types in the window, has a popover of it open, or listens to it with VoiceOver, which would lose its place.
    @MainActor static var inUse: Bool {
        if NSWorkspace.shared.isVoiceOverEnabled { return true }
        guard let key = NSApp?.keyWindow else { return false }
        return key !== NSApp?.mainWindow || key.firstResponder is NSText
    }
}

/// How long a flight's steps take; checks shorten them.
struct BoardFlightTimes {
    /// From the person's return until a flight that waited starts: macOS slides or fades the window in first.
    var settles = Duration.milliseconds(500)
    /// From the end of a clean under an open sheet until its dots leave: the sheet fades first.
    var fades = Duration.milliseconds(250)
    var lands = Duration.seconds(BoardFlight.lands)
    /// From the landing until the Result sheet may open.
    var rest = Duration.seconds(BoardFlight.holds - BoardFlight.lands)
}

/// A figure counting up inside a result line's words (`7.4 GB freed`), for a line that comes in while its sheet is open.
enum CountUp {
    /// `text` with its first size at `share` of its value, in the digits and the separator it is written with; `text` itself at 1 or
    /// with no size in it.
    static func text(_ text: String, share: Double) -> String {
        guard share < 1, let range = size(in: text) else { return text }
        let written = String(text[range])
        let mark = written.last { $0 == "," || $0 == "." }
        let places = mark.flatMap { written.lastIndex(of: $0) }.map { written.distance(from: $0, to: written.endIndex) - 1 } ?? 0
        guard let value = Double(written.replacingOccurrences(of: ",", with: ".")) else { return text }
        var now = String(format: "%.\(places)f", locale: Locale(identifier: "en_US_POSIX"), value * max(share, 0))
        if let mark { now = now.replacingOccurrences(of: ".", with: String(mark)) }
        return text.replacingCharacters(in: range, with: now)
    }

    /// The number before the first size unit. Core's sizes stay under 1,000, so a number holds one separator at most.
    private static func size(in text: String) -> Range<String.Index>? {
        let units = BoardFigure.units.compactMap { unit in
            text.range(of: "\\s\(unit)", options: .regularExpression)?.lowerBound
        }
        guard let end = units.min() else { return nil }
        var start = end
        while start > text.startIndex {
            let before = text.index(before: start)
            guard text[before].isASCII, text[before].isNumber || text[before] == "," || text[before] == "." else { break }
            start = before
        }
        return start < end ? start..<end : nil
    }
}
