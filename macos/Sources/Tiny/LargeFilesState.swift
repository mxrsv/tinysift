import Foundation
import Observation
import TinyEngine

/// The Large Files calls the page needs; `Engine` in the app, a fake in checks.
protocol LargeFilesEngine: Sendable {
    /// `root` nil scans the whole home; a folder inside the home lists only what lies inside it (Storage's `Find Large Files Here`).
    /// `groups34MinBytes` is where groups 3 and 4 start (LV-L5); the page asks for core's floor and filters its own list.
    func largeFilesScan(root: String?, groups34MinBytes: UInt64, mediaLibraries: Bool, deviceBackups: Bool, token: CancellationToken, progress: any ProgressListener) async throws
        -> FfiLargeFilesScan
    func largeFilesPreview(_ fileIds: [String]) async throws -> FfiLargeFilesPreview
    func largeFilesMove(_ previewId: String, token: CancellationToken, progress: any ProgressListener) async throws -> FfiLargeFilesMoveReport
    func largeFilesUndo(_ moveId: String) async throws -> FfiLargeFilesUndoReport
    /// Forgets the folder scan's list, preview and Undo in core; the whole home's stay (FS8, FS10).
    func largeFilesDiscardFolder() async
}

extension LargeFilesEngine {
    /// Fakes and fixtures hold no folder slot of core's.
    func largeFilesDiscardFolder() async {}
}

extension Engine: LargeFilesEngine {}

/// The Large Files page's state. Scan (free, on a click, never on open) → pick →
/// Move to Trash… → one confirmation → a move through core's one preview, once → Undo or Empty Trash. Core owns what is listed, what
/// it frees and every consent rule; this keeps the picks and the screen's phase. Swift hands core at most a scan root, which core validates (`large_files_root`), never a path to act on.
@MainActor @Observable
final class LargeFilesState {
    enum Phase: Equatable {
        case idle
        case scanning
        case found
        case failed(message: String)
        case cancelled
    }

    static let busyMessage = "Another operation is running, so nothing was scanned. Scan again when it finishes."

    private(set) var phase: Phase = .idle
    /// What the scan found at core's floor and what a move has not taken since, in core's order. The list shows `files`.
    private(set) var found: [FfiLargeFile] = []
    /// The rows at the size and age filters, in core's order: what the page lists (the kind chips narrow it further on the v2 page).
    var files: [FfiLargeFile] { found.filter(filter.passesLimits) }
    /// The sizes core offers (LV-L5): its floor, the size filter's choices and the default; the app types none of them.
    let sizes: FfiLargeFilesSizeFilters
    /// The kind chip and the size filter. Only hides rows: picks stay picks, and Move to Trash takes every one of them.
    private(set) var filter: LargeFilesFilter
    /// Folders core could not read: an empty list is then not "nothing there".
    private(set) var unreadableFolders: [String] = []
    /// Git projects core could not ask git about: their large files are not in the list.
    private(set) var uncheckedProjects: [String] = []
    /// The scan left the Photos, Music and TV libraries out: Full Disk Access was off when it started (`readsMediaLibraries`).
    private(set) var librariesLeftOut = false
    private(set) var picked: Set<String> = []
    /// The row the keys are on (↑ ↓, Return, Space); nil before any. It follows a click and the details modal's row.
    private(set) var focusedID: String?
    /// The row whose details modal is open (RM3); nil when it is closed. A file a move takes out of the list closes it.
    private(set) var detailsID: String?
    /// Moving or undoing: the buttons that start another operation are off.
    private(set) var isWorking = false
    /// A move or an Undo holds the shared action guard (a preview does not): its run is the window's running action.
    private(set) var holdsActionGuard = false
    /// How many files the running move is taking to the Trash; nil outside a move (a preview or an Undo is not one). UR-L1's notice
    /// shows while it is set and the move's own result replaces it.
    private(set) var moving: Int?
    /// The files of that move, for the word its line uses.
    private(set) var movingItems: [FfiLargeFile] = []
    /// How many of them the move is through, from core's progress.
    private(set) var movedSoFar = 0
    /// Stop was pressed and the move has not ended yet: core finishes the file in flight and attempts no other.
    private(set) var stopping = false
    /// The running scan keeps the last list on the page, to look at only, until it finishes (D291): not on a
    /// first scan, over an empty list, and for another folder.
    private(set) var keepsList = false
    /// Entries the running scan has looked at, from core's progress (status-display SR7); 0 before the first report.
    private(set) var checked: UInt64 = 0
    /// The latest move, until the next scan: what it did, with Undo while core still holds it.
    private(set) var lastMove: LargeFilesMoveSummary?
    /// When the last scan of this session finished with a list; nil before one. The board sheet's `scanned <age>`.
    private(set) var scannedAt: Date?
    /// The date of the list on the page, or of the one a running scan gives back when it stops.
    var listDate: Date? { scannedAt ?? beforeScan?.scannedAt }
    /// What the last move or Undo says, in one sentence.
    private(set) var notice: String?
    /// A refusal or failure from the last request (a preview, a move, an Undo), in words.
    private(set) var problem: String?
    /// Empty Trash after the latest move stopped because macOS refused TinySift's control of Finder: the notice says so in place of
    /// closing (R4). Cleared with the move's notice.
    private(set) var emptyTrashRefused = false
    let runRecorder = CleanRunRecorder()

    /// A write on another screen (a Clean, a Kept rule, an uninstall, a Homebrew run) holds core's gate alone and refuses this
    /// scan as busy. Another feature's scan does not. Set by `AppState`.
    @ObservationIgnored var writeElsewhere: () -> Bool = { false }
    /// Another feature's running scan, in the words the Move button shows ("Clean is scanning"); nil when none. A move and an
    /// Undo are writes, and core refuses a write while any scan runs (PR10). Set by `AppState`.
    @ObservationIgnored var scanElsewhere: () -> String? = { nil }
    /// The one write that runs is Homebrew's, which this scan may run beside (`AppState.scansBesideHomebrew`). A move still waits for it.
    @ObservationIgnored var runsBesideWrite: () -> Bool = { false }
    /// Full Disk Access is on. Without it, reading the Photos, Music or TV library makes macOS ask the person in the middle of a scan, so the
    /// scan leaves them out and the page says so.
    @ObservationIgnored var readsMediaLibraries: @MainActor () -> Bool = { false }
    /// Told the files a move of this page took and the ones its Undo put back, so every other list follows. Set by `AppState`.
    @ObservationIgnored var movedPaths: ([String]) -> Void = { _ in }
    @ObservationIgnored var returnedPaths: ([String]) -> Void = { _ in }
    /// What other tools and this page took since the list of `list`'s date, and the rows that left with it, for the Undo.
    @ObservationIgnored private var takenElsewhere: (list: Date?, paths: PathSet, files: [FfiLargeFile]) = (nil, PathSet(), [])
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var token: CancellationToken?
    @ObservationIgnored private var inFlight: Task<Void, Never>?
    @ObservationIgnored private let engine: any LargeFilesEngine
    @ObservationIgnored private let actions: ActionState
    @ObservationIgnored private let now: () -> Date

    init(engine: any LargeFilesEngine, actions: ActionState, now: @escaping () -> Date = Date.init,
         sizes: FfiLargeFilesSizeFilters = largeFilesSizeFilters()) {
        self.engine = engine
        self.actions = actions
        self.now = now
        self.sizes = sizes
        filter = LargeFilesFilter(kind: nil, minBytes: sizes.defaultBytes)
    }

    var isScanning: Bool { phase == .scanning }
    /// A scan, a preview, a move or an Undo of this screen is running, or core still ends the scan Stop was pressed on.
    var isBusy: Bool { isScanning || isWorking || isEndingScan }
    var scanBlocked: Bool { runsBesideWrite() ? isBusy : writeBlocked }
    /// A move and an Undo wait for every write and for this screen's own work.
    var writeBlocked: Bool { isBusy || writeElsewhere() || actions.isRunning }
    /// The write on another screen holding the scan up, by name (`AppState.runningWrite`).
    @ObservationIgnored var heldBy: () -> String? = { nil }
    /// A held Scan says why in its tooltip (SR6).
    var scanHeldReason: String? { runsBesideWrite() ? nil : writeHeldReason }
    /// The write a move waits for, by name.
    var writeHeldReason: String? { heldBy().map(RunningScan.waitFor) }
    /// Why Move to Trash waits although files are picked: another feature's scan runs. Nil when nothing holds it up.
    var moveBlockedReason: String? { scanElsewhere() }
    /// The groups the list shows under both filters; an empty group is not drawn.
    var sections: [LargeFilesSection] { LargeFilesSection.sections(of: found.filter(filter.shows), picked: picked) }
    /// Every pick, whether a filter shows it or not: exactly what Move to Trash takes (`requestMove`).
    var pickedFiles: [FfiLargeFile] { found.filter { picked.contains($0.id) } }
    var canMove: Bool { !picked.isEmpty && phase == .found && !isWorking && !writeBlocked && moveBlockedReason == nil }

    // MARK: Scan

    /// The folder the scans list, from Storage's `Find Large Files Here` (NL-F53); nil
    /// for the whole home. Scan Again keeps it; `scan(in: nil)` goes back to the whole home.
    private(set) var root: String?

    /// An explicit scan of the current folder (the whole home unless `scan(in:)` chose one). A scan that finishes replaces the earlier
    /// result, picks and the move's Undo; one that stops or fails gives them back (`beforeScan`).
    @discardableResult
    func scan() -> Task<Void, Never>? { scan(in: root) }

    /// An explicit scan listing only what lies inside `folder` (nil: the whole home); later scans keep it.
    @discardableResult
    func scan(in folder: String?) -> Task<Void, Never>? {
        guard !scanBlocked else { return nil }
        // The line of an earlier failed scan is not kept: this scan's own end says what happened to it.
        var ownProblem = problem
        if let failedScan, problem == failedScan.line { ownProblem = failedScan.kept }
        failedScan = nil
        beforeScan = phase == .found ? BeforeScan(root: root, found: found, picked: picked, scannedAt: scannedAt, filter: filter, focusedID: focusedID,
                                                  lastMove: lastMove, notice: notice, problem: ownProblem, emptyTrashRefused: emptyTrashRefused) : nil
        // The home itself is the whole scan.
        let next = folder == NSHomeDirectory() ? nil : folder
        keepsList = phase == .found && !found.isEmpty && next == root
        root = next
        supersede()
        let id = generation
        let token = CancellationToken()
        self.token = token
        phase = .scanning
        let mediaLibraries = readsMediaLibraries()
        let deviceBackups = DeviceBackupsSwitch.isOn
        if keepsList { problem = ownProblem } else { clearList() }
        checked = 0
        let engine = engine
        let asked = root
        let floor = sizes.floorBytes
        let relay = ProgressRelay { update in Task { @MainActor [weak self] in self?.receive(update, for: id) } }
        let task = Task {
            do {
                let scan = try await engine.largeFilesScan(root: asked, groups34MinBytes: floor, mediaLibraries: mediaLibraries, deviceBackups: deviceBackups, token: token, progress: relay)
                if endingScan == id {
                    // Core had finished before Stop reached it and holds only the new list now, so the page shows that one: the ids of
                    // the list Stop gave back would no longer move anything.
                    endingScan = nil
                    root = asked
                    clearList()
                } else if generation != id {
                    return
                } else if keepsList {
                    keepsList = false
                    clearList()
                }
                beforeScan = nil
                found = scan.files
                unreadableFolders = scan.unreadableFolders
                uncheckedProjects = scan.uncheckedProjects
                librariesLeftOut = !mediaLibraries
                scannedAt = now()
                phase = .found
            } catch {
                if endingScan == id { endingScan = nil }
                guard generation == id else { return }
                end(with: Self.failure(error))
            }
        }
        inFlight = task
        return task
    }

    /// Empties the page for a new scan's list.
    private func clearList() {
        found = []
        picked = []
        scannedAt = nil
        // A new list starts on every kind: a chip picked for the last list would hide rows of this one with nothing picked to say so.
        // The size filter stays: it is where the person wants groups 3 and 4 to start, not a view of one list.
        // The age filter stays for the same reason, measured from now.
        filter = LargeFilesFilter(kind: nil, minBytes: filter.minBytes, age: filter.age, now: now())
        focusedID = nil
        detailsID = nil
        lastMove = nil
        notice = nil
        problem = nil
        emptyTrashRefused = false
    }

    /// The folders to leave alone changed and core dropped its list: the page is as before a scan. A move's Undo is core's still, and stays.
    func forgetList() {
        guard !isBusy else { return }
        beforeScan = nil
        found = []
        picked = []
        scannedAt = nil
        focusedID = nil
        detailsID = nil
        problem = nil
        phase = .idle
    }

    /// Core counts entries visited in `completed`; its first and last events are markers (0 and 1), so only a larger count is kept.
    private func receive(_ update: FfiProgress, for id: Int) {
        guard generation == id, isScanning, update.completed > checked else { return }
        // Core reports every 2,000 entries, dozens a second on a big home: the count redraws at most every `checkedPace`.
        let at = now()
        guard checked == 0 || at.timeIntervalSince(checkedAt) >= Self.checkedPace else { return }
        checkedAt = at
        checked = update.completed
    }

    static let checkedPace: TimeInterval = 0.25
    @ObservationIgnored private var checkedAt = Date.distantPast

    /// Stops the move before its next file (UR-L1): core checks the token before each file, so what already moved stays in the Trash,
    /// Undo covers exactly those files, and the report says which were not attempted. Never touches a scan, a preview or an Undo.
    func stopMove() {
        guard isWorking, holdsActionGuard, moving != nil, !stopping else { return }
        stopping = true
        token?.cancel()
    }

    /// Stops the scan and keeps none of its result. The list from before it comes back at once; its Move and Undo wait until core has
    /// ended the scan (`endingScan`), which would refuse them as busy.
    func cancel() {
        guard isScanning else { return }
        if beforeScan != nil { endingScan = generation }
        supersede()
        end(with: .cancelled)
    }

    /// The finished list a running scan would replace, with what the person did on it; nil when there was none. Core keeps its own list
    /// and the move's Undo until a scan finishes, so after a failure or a Stop core took the same ids still move and Undo still works.
    private struct BeforeScan {
        let root: String?
        let found: [FfiLargeFile]
        let picked: Set<String>
        let scannedAt: Date?
        let filter: LargeFilesFilter
        let focusedID: String?
        var lastMove: LargeFilesMoveSummary?
        var notice: String?
        let problem: String?
        var emptyTrashRefused: Bool
    }

    @ObservationIgnored private var beforeScan: BeforeScan?
    /// The stopped scan core has not answered yet, by its generation, while the list from before it is back on the page.
    private var endingScan: Int?
    var isEndingScan: Bool { endingScan != nil }
    /// Core holds its scan slot for this state: a scan runs, or a stopped rescan has not ended yet. A write elsewhere waits for it.
    var holdsSlot: Bool { isScanning || isEndingScan }
    /// The scan core runs for this state now, stopped or not; it ends when core has answered.
    var scanInCore: Task<Void, Never>? { holdsSlot ? inFlight : nil }
    /// The line a failed scan left on the list it gave back, and what the line said before it.
    @ObservationIgnored private var failedScan: (line: String, kept: String?)?

    /// A scan ended with no list of its own: the list from before it comes back as it was, and a failure says why on its line. With no
    /// earlier list the page shows `outcome`.
    private func end(with outcome: Phase) {
        guard let before = beforeScan else { phase = outcome; return }
        beforeScan = nil
        // A list kept on the page is still there, with whatever the person opened or filtered while the scan ran.
        if !keepsList { restore(before) }
        keepsList = false
        if case .failed(let message) = outcome {
            let line = [before.problem, message == Self.busyMessage ? message : Self.rescanFailed(message)].compactMap { $0 }.joined(separator: " · ")
            problem = line
            failedScan = (line, before.problem)
        }
        phase = .found
    }

    private func restore(_ before: BeforeScan) {
        root = before.root
        found = before.found
        picked = before.picked
        scannedAt = before.scannedAt
        filter = before.filter
        focusedID = before.focusedID
        lastMove = before.lastMove
        notice = before.notice
        problem = before.problem
        emptyTrashRefused = before.emptyTrashRefused
    }

    /// A scan that failed over an earlier list, which stays.
    static func rescanFailed(_ message: String) -> String { "The new scan failed, so this is still the earlier list. \(message)" }

    private func supersede() {
        generation += 1
        token?.cancel()
        token = nil
    }

    private static func failure(_ error: any Error) -> Phase {
        if let error = error as? FfiError {
            if case .Busy = error { return .failed(message: busyMessage) }
            if case .Cancelled = error { return .cancelled }
        }
        return .failed(message: ActionCopy.describe(error))
    }

    // MARK: Picks

    /// The picks wait while a move, a preview or an Undo runs, and while a scan reads the disk again under the kept list.
    var ticksLocked: Bool { isWorking || isScanning }

    func isPicked(_ id: String) -> Bool { picked.contains(id) }

    func toggle(_ id: String) {
        // Only a row the list shows; a pick a filter hides is cleared with Clear or after Show.
        guard !ticksLocked, sections.contains(where: { $0.files.contains { $0.id == id && !$0.isElsewhere } }) else { return }
        if picked.contains(id) { picked.remove(id) } else { picked.insert(id) }
    }

    /// Picks every row of the group, or clears them when they are all picked already.
    func togglePickAll(_ group: LargeFilesGroup) {
        guard !ticksLocked, group.canPickAll, let section = sections.first(where: { $0.group == group }) else { return }
        let ids = Set(section.files.map(\.id))
        if section.allPicked { picked.subtract(ids) } else { picked.formUnion(ids) }
    }

    func clearPicks() { if !ticksLocked { picked = [] } }

    // MARK: Details

    /// The file the keys are on, while it is still in the list.
    var focusedFile: FfiLargeFile? { focusedID.flatMap { id in found.first { $0.id == id && filter.shows($0) } } }

    /// The file the details modal shows, while it is still in the list.
    var detailsFile: FfiLargeFile? { detailsID.flatMap { id in found.first { $0.id == id && filter.shows($0) } } }

    /// A click on a row that cannot be picked (group 5): the keys move to it, nothing opens.
    func focus(_ id: String) {
        guard found.contains(where: { $0.id == id && filter.shows($0) }) else { return }
        focusedID = id
    }

    /// A row's `›` or Return (RM3): opens the modal on this row and puts the keys on it, so closing returns there.
    func openDetails(_ id: String) {
        guard found.contains(where: { $0.id == id && filter.shows($0) }) else { return }
        focusedID = id
        detailsID = id
    }

    func closeDetails() { detailsID = nil }

    // MARK: Filters (LV-L5)

    /// A kind chip: that kind alone, or every kind again (`LookKindChipsRows.next`; `All` passes nil and leaves the size filter alone). The modal closes when its row leaves the list.
    func showKind(_ kind: LargeFilesLens?) { refilter(filter.with(kind: kind)) }

    /// The size filter (the chip at the row's end in look v2, UR-L2): where groups 3 and 4 start, one of core's choices.
    func setSizeFilter(_ bytes: UInt64) {
        guard sizes.choicesBytes.contains(bytes) else { return }
        refilter(LargeFilesFilter(kind: filter.kind, minBytes: bytes, age: filter.age, now: now()))
    }

    /// The age filter: only files that have not changed for that long, in every group.
    func setAgeFilter(_ age: LargeFilesAge) {
        refilter(LargeFilesFilter(kind: filter.kind, minBytes: filter.minBytes, age: age, now: now()))
    }

    /// `Show` beside hidden picks and `Show all` in the empty filter box: every kind and age, and the size filter lowered to the choice that
    /// shows every pick; with nothing to list even then, core's floor.
    func showAll() {
        let hiddenSizes = pickedFiles.filter { !filter.passesSize($0) }.compactMap(\.sizeFilterBytes)
        var bytes = filter.minBytes
        if let smallest = hiddenSizes.min() { bytes = sizes.choicesBytes.filter { $0 <= smallest }.max() ?? sizes.floorBytes }
        if !found.contains(where: LargeFilesFilter(kind: nil, minBytes: bytes).shows) { bytes = sizes.floorBytes }
        refilter(LargeFilesFilter(kind: nil, minBytes: bytes))
    }

    /// The newest device backup of the list, when there is more than one: its row says so.
    var newestBackupID: String? { LargeFilesBackupCopy.newest(in: found) }

    /// The figure above the list and the chips' counts read the same rows the list holds.
    var summary: LargeFilesSummary { LargeFilesSummary(found: found, filter: filter) }
    /// The board's tile and the sidebar: every file Move to Trash could take, whatever the filters show, so it is the sheet's figure with
    /// no filter on. A row to remove elsewhere (a virtual machine) and a device backup are not in it, as they are not in the sheet's total.
    var foundTotal: LargeFilesFigure { LargeFilesSummary(found: found, filter: unfiltered).total }
    /// The size `foundTotal` starts from (`100 MB`), for the tile's caption.
    var floorShort: String { unfiltered.floorShort }
    private var unfiltered: LargeFilesFilter { LargeFilesFilter(kind: nil, minBytes: sizes.floorBytes) }
    var pickLine: LargeFilesPickLine { LargeFilesPickLine(picked: pickedFiles, filter: filter) }

    private func refilter(_ next: LargeFilesFilter) {
        filter = next
        if let focusedID, !found.contains(where: { $0.id == focusedID && next.shows($0) }) { self.focusedID = nil }
        if let detailsID, !found.contains(where: { $0.id == detailsID && next.shows($0) }) { self.detailsID = nil }
    }

    /// The group that draws `id` only once its "N more" row is opened: the page opens it when the arrows land on such a row, so the
    /// row the keys are on is always on screen.
    func groupHiding(_ id: String?) -> LargeFilesGroup? {
        guard let id else { return nil }
        return sections.first { $0.hidden.contains { $0.id == id } }?.group
    }

    /// ↑ and ↓: the next or previous row in the order the list shows, stopping at the ends. With no row focused, ↓ focuses the first row.
    func moveFocus(_ step: Int) {
        let order = sections.flatMap(\.files).map(\.id)
        guard !order.isEmpty else { return }
        guard let current = focusedID.flatMap({ order.firstIndex(of: $0) }) else {
            focusedID = step > 0 ? order.first : order.last
            return
        }
        focusedID = order[min(max(current + step, 0), order.count - 1)]
    }

    // MARK: Move to Trash

    /// Move to Trash…: a fresh preview of exactly the picked files, then hands `present` the confirmation (TR1). A file a saved rule
    /// holds leaves the picks and the confirmation.
    /// `only` moves that one file instead of the picks (the details modal's Move to Trash…), through the same preview.
    @discardableResult
    func requestMove(only id: String? = nil, present: @escaping @MainActor (ConfirmationCopy, String) -> Void) -> Task<Void, Never>? {
        let asked = id.map { [$0] } ?? pickedFiles.map(\.id)
        guard !asked.isEmpty, phase == .found, !isWorking, !writeBlocked, moveBlockedReason == nil, asked.allSatisfy({ ask in found.contains { $0.id == ask && !$0.isElsewhere } })
        else { return nil }
        // A copy and what it needs to stay in one move: core refuses the whole preview, so the page names the pair first.
        let askedFiles = found.filter { asked.contains($0.id) }
        if let conflict = LargeFilesPickConflict.first(in: askedFiles) { problem = conflict.text; return nil }
        // The picks the filters hide now, so the confirmation names them first (Move takes every pick, shown or not).
        let hidden = Set(askedFiles.filter { !filter.shows($0) }.map(\.id))
        problem = nil
        isWorking = true
        let engine = engine
        return Task {
            defer { isWorking = false }
            do {
                let preview = try await engine.largeFilesPreview(asked)
                picked.subtract(preview.heldIds)
                guard !preview.items.isEmpty else {
                    problem = LargeFilesCopy.held
                    return
                }
                // Held before the dialog opens, so an answer that comes back at once still finds it.
                previewed = preview
                present(LargeFilesCopy.confirmation(preview.items, hidden: hidden, newestBackup: newestBackupID), preview.previewId)
            } catch {
                problem = Self.refusal(error)
                if case .PreviewInvalid = error as? FfiError { phase = .idle; found = []; picked = [] }
            }
        }
    }

    /// The preview whose confirmation is open: only it can run, and only once.
    private var previewed: FfiLargeFilesPreview?
    /// A preview, a move or an Undo runs, or a move's confirmation is open: a folder's list in any of these stays on its page
    /// (FS8), so the answer never reaches a list the page no longer draws.
    var holdsFolderPage: Bool { isWorking || previewed != nil }

    /// Maps the confirmation once. A confirmed preview moves exactly its files; a cancelled one is dropped unspent.
    @discardableResult
    func finishConfirmation(_ confirmed: Bool, previewId: String) -> Task<Void, Never>? {
        guard let preview = previewed, preview.previewId == previewId else { return nil }
        previewed = nil
        guard confirmed else { return nil }
        // A scan that started elsewhere while the confirmation was open: core would refuse the move, so nothing is sent.
        if let scan = scanElsewhere() { problem = ActionCopy.waitsForScan(scan); return nil }
        let summary = "Move \(LargeFilesBackupCopy.count(preview.items.count, of: preview.items)) to the Trash"
        let marker = UUID()
        guard actions.beginTracked(marker, summary: summary, items: preview.items.map { PlannedRemoval(path: $0.path, bytes: $0.freesBytes) }) else {
            problem = actions.notice?.text ?? ActionCopy.busy.text
            return nil
        }
        let started = now()
        runRecorder.begin(CleanRunReport(largeFiles: preview, startedAt: started), at: started)
        let engine = engine
        let token = CancellationToken()
        self.token = token
        isWorking = true
        holdsActionGuard = true
        moving = preview.items.count
        movingItems = preview.items
        movedSoFar = 0
        notice = nil
        problem = nil
        emptyTrashRefused = false
        let relay = ProgressRelay { update in
            Task { @MainActor [weak self] in
                guard let self, let total = self.moving, update.operation == "trash" else { return }
                movedSoFar = min(total, max(movedSoFar, Int(clamping: update.completed)))
            }
        }
        return Task {
            defer { actions.endTracked(marker); isWorking = false; holdsActionGuard = false; moving = nil; stopping = false }
            do {
                let report = try await engine.largeFilesMove(preview.previewId, token: token, progress: relay)
                runRecorder.finishRun(report, items: preview.items, at: now())
                applyMove(report, shown: preview.items)
                movedPaths(report.results.filter { $0.outcome == .movedToTrash }.map(\.path))
                actions.onRemoved(BoardRemoval(tile: AppState.Screen.largeFiles.rawValue, moved: report.bytesMovedToTrash,
                                               wentWrong: report.failedCount > 0 || report.skippedCount > 0 || report.stopped != nil))
            } catch let error as FfiError {
                runRecorder.fail(String(describing: error), at: now())
                problem = Self.refusal(error)
            } catch {
                runRecorder.fail(String(describing: error), at: now())
                // A Rust panic or bridge failure: files may or may not have moved.
                actions.post(ActionCopy.unknownOutcome(summary))
                problem = "TinySift could not confirm what moved. Check the Trash and the folders before scanning again."
            }
        }
    }

    private func applyMove(_ report: FfiLargeFilesMoveReport, shown: [FfiLargeFile]) {
        let summary = LargeFilesMoveSummary(report: report, files: shown)
        drop(Set(summary.files.map(\.id)))
        // A copy whose original this move took is no copy any more.
        leave(with: summary.files.map(\.path))
        // A run that moved nothing leaves the previous move's Undo as it was (core keeps it too).
        if summary.moved > 0 { lastMove = summary }
        notice = summary.moved > 0 ? LargeFilesCopy.moved(summary) : LargeFilesCopy.moveFailed
        problem = LargeFilesCopy.stayedReasons(summary.reasons)
        if let stopped = report.stopped { problem = LargeFilesCopy.stopped(stopped, notAttempted: summary.notAttempted, of: shown) }
    }

    private func drop(_ gone: Set<String>) {
        found.removeAll { gone.contains($0.id) }
        picked.subtract(gone)
        if let focusedID, gone.contains(focusedID) { self.focusedID = nil }
        if let detailsID, gone.contains(detailsID) { self.detailsID = nil }
    }

    /// Back in the list in core's order: what each frees, largest first. A row whose file or original is still taken waits for that Undo.
    private func relist(_ files: [FfiLargeFile]) {
        let away = takenElsewhere.list == listDate ? takenElsewhere.paths : PathSet()
        takenElsewhere.files += files.filter { $0.isGone(with: away) }
        found = (found + files.filter { !$0.isGone(with: away) }).sorted { $0.freesBytes > $1.freesBytes }
    }

    // MARK: Other tools' moves

    /// Another tool took `paths`: the files at or inside them, and the copies whose original was there, leave the list, the picks and
    /// every figure. Nothing is scanned.
    func removedElsewhere(paths: [String]) { leave(with: paths) }

    private func leave(with paths: [String]) {
        if takenElsewhere.list != listDate { takenElsewhere = (listDate, PathSet(), []) }
        takenElsewhere.paths.insert(paths)
        let taken = PathSet(paths)
        let gone = found.filter { $0.isGone(with: taken) }
        takenElsewhere.files += gone
        drop(Set(gone.map(\.id)))
    }

    /// Another tool's Undo put `paths` back: their files are listed again, not picked. A list scanned since already says what is there.
    func returnedElsewhere(paths: [String]) { comeBack(with: paths) }

    private func comeBack(with paths: [String]) {
        guard phase != .idle, takenElsewhere.list == listDate else { return }
        takenElsewhere.paths.remove(paths)
        let waiting = takenElsewhere.files
        takenElsewhere.files = []
        relist(waiting)
    }

    /// Whether the last move can be put back: core still holds it, and something moved.
    var canUndo: Bool { lastMove?.moveID != nil && !isBusy && !actions.isRunning && scanElsewhere() == nil }

    // MARK: Undo

    /// Puts the last move's files back where they were. Nothing is replaced; each file answers for itself.
    @discardableResult
    func undo() -> Task<Void, Never>? {
        guard canUndo, let move = lastMove, let moveID = move.moveID else { return nil }
        // A mutation like any other: the shared guard and an in-flight marker cover it while it runs.
        let marker = UUID()
        guard actions.beginTracked(marker, summary: "Put \(LargeFilesBackupCopy.count(move.files.count, of: move.files)) back from the Trash") else {
            problem = actions.notice?.text ?? ActionCopy.busy.text
            return nil
        }
        isWorking = true
        holdsActionGuard = true
        let engine = engine
        return Task {
            defer { actions.endTracked(marker); isWorking = false; holdsActionGuard = false }
            do {
                let report = try await engine.largeFilesUndo(moveID)
                let back = Set(report.results.filter { $0.outcome == .restored }.map(\.fileId))
                // Not while the page is as before a scan (`forgetList`): core has no list to act on.
                let restored = move.files.filter { back.contains($0.id) }
                if phase != .idle { relist(restored) }
                comeBack(with: restored.map(\.path))
                returnedPaths(restored.map(\.path))
                let stayed = move.files.filter { !back.contains($0.id) }
                lastMove = stayed.isEmpty ? nil : move.keeping(stayed)
                notice = LargeFilesCopy.undone(report, of: move.files)
                problem = nil
            } catch {
                problem = Self.refusal(error)
            }
        }
    }

    /// Dismisses the move's notice once the person has seen it (and Empty Trash has gone, which takes the Undo with it).
    func dismissMove() {
        lastMove = nil
        notice = nil
        emptyTrashRefused = false
        beforeScan?.lastMove = nil
        beforeScan?.notice = nil
        beforeScan?.emptyTrashRefused = false
    }

    /// A Clean elsewhere emptied the Trash (`AppState.trashEmptied(by:)`): nothing is left there to put back or to empty, so Undo and
    /// Empty Trash end as they do once an Undo put every file back. The line stays with what moved and what stayed.
    func trashEmptied() {
        // A scan that runs meanwhile must not bring back an Undo whose files are gone.
        if let move = beforeScan?.lastMove {
            if beforeScan?.notice == LargeFilesCopy.moved(move) { beforeScan?.notice = LargeFilesCopy.emptied(move) }
            beforeScan?.lastMove = nil
            beforeScan?.emptyTrashRefused = false
        }
        guard let move = lastMove else { return }
        // An Undo's own line (`2 files put back`) already says what happened; only the move's line promises space.
        if notice == LargeFilesCopy.moved(move) {
            notice = LargeFilesCopy.emptied(move)
            if move.stayed == 0 { settledNotice = notice }
        }
        lastMove = nil
        emptyTrashRefused = false
    }

    /// The notice of a move that left nothing behind, once its Trash was emptied.
    @ObservationIgnored private var settledNotice: String?

    /// Empty Trash on the sheet emptied the Trash. The sheet then says what that freed, so a move's line ends unless
    /// it says what stayed.
    func trashEmptiedHere() {
        guard notice != settledNotice else { return dismissMove() }
    }

    /// Empty Trash ended on macOS refusing Finder Automation (R4): the move's notice stays, and says why.
    func noteEmptyTrashRefused() { emptyTrashRefused = true }

    /// The floating notice's close button (look v2, LV-L4): the move's line, its Undo and the problem line go together. Nothing runs.
    func dismissNotice() {
        guard !isWorking else { return }
        dismissMove()
        problem = nil
    }

    private static func refusal(_ error: any Error) -> String {
        guard let error = error as? FfiError else { return ActionCopy.describe(error) }
        if case .PreviewInvalid = error { return "The list is out of date. Nothing was moved; scan again." }
        if case .ProtectionChanged = error { return "The list of kept paths changed. Nothing was moved; scan again to review it." }
        return "Nothing was moved. \(ActionCopy.describe(error))"
    }
}

extension LargeFilesMoveSummary {
    /// The same move with only `files` left to put back.
    func keeping(_ files: [FfiLargeFile]) -> LargeFilesMoveSummary {
        LargeFilesMoveSummary(moveID: moveID, moved: files.count, stayed: stayed, notAttempted: notAttempted, freed: freed, files: files, reasons: reasons)
    }
}

/// Empty Trash after a Large Files move: the Trash row's own scan, preview and red confirmation, the way Smart Clean's done view
/// does it (FG3).
@MainActor enum LargeFilesTrash {
    /// `confirm` replaces the app's own dialog; checks pass theirs. `read` runs once the Trash was
    /// scanned for it, `started` when the confirmed run began, `unasked` when the press ended with no confirmation shown.
    static func empty(clean: CleanState, navigation: CleanCardsNavigation, ask: CleanAsk = CleanAsk(),
                      confirm: (@MainActor (CleanState, ConfirmationCopy, String, @escaping @MainActor (Bool) -> Void) -> Void)? = nil,
                      read: @escaping @MainActor () -> Void = {}, started: @escaping @MainActor () -> Void = {},
                      unasked: @escaping @MainActor () -> Void = {}, finished: @escaping @MainActor () -> Void) {
        var operations = CleanCardsOperations(
            clean: clean, navigation: navigation, screen: .filesTrash,
            hooks: CleanRowsHooks(cleanConfirmed: { confirmed in
                if confirmed.run != nil { started() }
                Task {
                    await confirmed.run?.value
                    finished()
                }
            }, noConfirmation: unasked, trashNotRead: { if clean.scanFailed { unasked() } }, trashScanned: read))
        if let confirm { operations.showConfirmation = confirm }
        operations.ask = ask
        operations.emptyTrash()
    }

    /// What a confirmed Empty Trash came to, for the result line it was pressed on: `emptied` ends the line and its Undo (the Trash is
    /// empty, nothing is left to put back); `refused` keeps them and says Finder said no; `notEmptied` keeps them as they were, since a
    /// run that never started, threw, stopped or failed on an item left the Trash as it was or only partly emptied.
    enum Outcome: Equatable { case emptied, refused, notEmptied }

    /// `ran`: this confirmation produced a report of its own (an earlier run's report never counts).
    static func outcome(ran: Bool, report: FfiRemovalReport?) -> Outcome {
        guard ran, let report else { return .notEmptied }
        if finderRefused(report) { return .refused }
        let emptied = report.results.contains { $0.outcome == .trashEmptied }
        let failed = report.stopped != nil || report.failedCount > 0
            || report.results.contains { if case .failed = $0.outcome { true } else { false } }
        return emptied && !failed ? .emptied : .notEmptied
    }

    /// The run stopped on macOS refusing Finder Automation, or one of its items failed for it (R4).
    static func finderRefused(_ report: FfiRemovalReport?) -> Bool {
        guard let report else { return false }
        if report.stopped == .automationDenied { return true }
        return report.results.contains { if case .failed(.automationDenied, _, _) = $0.outcome { true } else { false } }
    }
}
