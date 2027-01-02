import Foundation
import Observation
import TinyEngine

/// The Duplicates calls the page needs; `Engine` in the app, a fake in checks.
protocol DuplicatesEngine: Sendable {
    /// `root` nil scans the whole home; a folder inside the home lists only what lies inside it, kept apart from the home's list (R1).
    func duplicatesScan(root: String?, token: CancellationToken, progress: any ProgressListener) async throws -> FfiDuplicatesScan
    func duplicatesEvaluate(_ selections: [FfiDuplicatesSelection]) async throws -> FfiDuplicatesEvaluation
    func duplicatesPreview(_ selections: [FfiDuplicatesSelection]) async throws -> FfiDuplicatesPreview
    func duplicatesMove(_ previewId: String, token: CancellationToken, progress: any ProgressListener) async throws -> FfiDuplicatesMoveReport
    func duplicatesUndo(_ moveId: String) async throws -> FfiDuplicatesUndoReport
    /// Forgets the folder scan's list, preview and Undo in core; the home's stay.
    func duplicatesDiscardFolder() async
}

extension Engine: DuplicatesEngine {}

/// A Duplicates scan of one folder waits for what folders left behind to settle in core (a discard, a stopped scan), like Large Files'.
struct FolderDuplicatesEngine: DuplicatesEngine {
    let base: any DuplicatesEngine
    let root: String
    var after: Task<Void, Never>?

    func duplicatesScan(root _: String?, token: CancellationToken, progress: any ProgressListener) async throws -> FfiDuplicatesScan {
        await after?.value
        if token.isCancelled() { throw FfiError.Cancelled }
        return try await base.duplicatesScan(root: root, token: token, progress: progress)
    }

    func duplicatesEvaluate(_ selections: [FfiDuplicatesSelection]) async throws -> FfiDuplicatesEvaluation {
        try await base.duplicatesEvaluate(selections)
    }

    func duplicatesPreview(_ selections: [FfiDuplicatesSelection]) async throws -> FfiDuplicatesPreview {
        try await base.duplicatesPreview(selections)
    }

    func duplicatesMove(_ previewId: String, token: CancellationToken, progress: any ProgressListener) async throws -> FfiDuplicatesMoveReport {
        try await base.duplicatesMove(previewId, token: token, progress: progress)
    }

    func duplicatesUndo(_ moveId: String) async throws -> FfiDuplicatesUndoReport { try await base.duplicatesUndo(moveId) }

    func duplicatesDiscardFolder() async { await base.duplicatesDiscardFolder() }
}

/// Duplicates on one folder (R1): its own state beside the whole home's.
@MainActor final class DuplicatesFolder {
    let path: String
    let fromStorage: Bool
    let state: DuplicatesState

    init(path: String, fromStorage: Bool, state: DuplicatesState) {
        self.path = path
        self.fromStorage = fromStorage
        self.state = state
    }

    var display: String { FolderScopePath.display(path) }
}

/// One group as the page shows it: core's members still listed, the keeper (core's K1 suggestion until the user picks another), its
/// figures for that keeper, and the copies ticked. The keeper is never ticked; a copy that frees nothing never is either.
struct DuplicatesGroup: Identifiable, Equatable, Sendable {
    let id: String
    let kind: DuplicatesKind
    /// One copy's size.
    let bytes: UInt64
    /// The suggested keeper and the rule that chose it: core's K1, or `withoutAway`'s when core's own pick is gone.
    private(set) var suggested: String
    private(set) var suggestedReason: String
    /// The copies still listed, keeper included, in core's order.
    var members: [FfiDuplicateMember]
    /// What each copy frees with the current keeper (`figures.keeper`).
    var figures: DuplicatesFigures
    /// The copies that go; empty while the group is unticked.
    var picked: Set<String> = []
    /// Core's figure for exactly `picked` with this keeper (`duplicates_evaluate`), once it has answered; the local sum shows until then.
    var core: DuplicatesCoreFigure?

    init(_ group: FfiDuplicateGroup) {
        id = group.id
        kind = DuplicatesKind(core: group.kind)
        bytes = group.bytes
        suggested = group.keeperId
        suggestedReason = group.keepReason
        members = group.members
        figures = DuplicatesFigures(group: group)
    }

    var keeper: String { figures.keeper }
    var keeperMember: FfiDuplicateMember? { members.first { $0.id == keeper } }
    var keeperIsSuggested: Bool { keeper == suggested }
    /// Why this copy stays, in the page's words (R5).
    var reason: String { keeperIsSuggested ? DuplicatesKeepReason.words(suggestedReason) : DuplicatesKeepReason.yourPick }
    /// The copies a tick of the whole group takes, in core's order.
    var tickable: [String] { figures.tickable(in: members.map(\.id)) }
    var tick: DuplicatesTick {
        let all = tickable
        if picked.isEmpty || all.isEmpty { return .off }
        return all.allSatisfy(picked.contains) ? .on : .mixed
    }
    var isTicked: Bool { !picked.isEmpty }
    /// Core's answer, while it still describes these ticks and this keeper.
    private var coreNow: DuplicatesCoreFigure? { core.flatMap { $0.picked == picked && $0.keeper == keeper ? $0 : nil } }
    /// What moving the ticked copies frees once the Trash is emptied: core's figure for these ticks when it has answered, else the sum
    /// of each copy's own figure (the same number for a group with no clone family and no hard links).
    var frees: UInt64 { coreNow?.bytes ?? figures.frees(picked) }
    /// What moving every extra copy would free: the group's figure before a tick.
    var extra: UInt64 { figures.frees(Set(tickable)) }
    var isExact: Bool { coreNow?.exact ?? figures.exact }
    /// Where the local sum can miss what core counts: a clone family, a copy with links outside the group, or a locked copy.
    var asksCore: Bool {
        !figures.together.isEmpty || members.contains { !$0.otherLinks.isEmpty || figures.copies[$0.id]?.lock != nil }
    }
    /// What a tick of the group would hand core: the keeper and the ticked copies in core's order.
    var selection: FfiDuplicatesSelection {
        FfiDuplicatesSelection(groupId: id, keeperId: keeper, memberIds: members.map(\.id).filter(picked.contains))
    }
    /// The file name the row shows: the keeper's.
    var name: String { ((keeperMember?.path ?? members.first?.path ?? "") as NSString).lastPathComponent }

    /// The group without the copies another tool took (`away`); nil when what is left frees nothing. With the keeper taken, core's own
    /// suggestion stays while it is listed, else the first copy left by path. Where core alone can say what the rest then frees (the
    /// keeper gone from a group that `asksCore`, or one clone of a family gone), the group waits for the next scan.
    func without(away: PathSet) -> DuplicatesGroup? {
        let gone = Set(members.filter { $0.isAway(away) }.map(\.id))
        guard !gone.isEmpty else { return self }
        var group = self
        group.members.removeAll { gone.contains($0.id) }
        guard group.members.count > 1, let first = group.members.first else { return nil }
        guard figures.together.isDisjoint(with: gone) || figures.together.isSubset(of: gone) else { return nil }
        if gone.contains(keeper) {
            guard !asksCore else { return nil }
            if gone.contains(suggested) {
                group.suggested = first.id
                group.suggestedReason = "first_by_path"
            }
            group.figures = figures.keeping(group.suggested, without: gone)
        } else {
            group.figures = figures.without(gone)
        }
        group.picked = picked.filter { !gone.contains($0) && group.figures.tickable($0) }
        return group.tickable.isEmpty ? nil : group
    }
}

extension FfiDuplicateMember {
    /// Another tool took a link of it, or something inside it where it is a folder. A copy with any link gone is no longer listed, as
    /// after a move from here.
    func isAway(_ away: PathSet) -> Bool { ([path] + otherLinks).contains(where: away.touches) }
}

/// Core's figure for one group's ticks with one keeper (`duplicates_evaluate`).
struct DuplicatesCoreFigure: Equatable, Sendable {
    let picked: Set<String>
    let keeper: String
    let bytes: UInt64
    let exact: Bool
}

/// The scan's progress in its three stages (R10).
struct DuplicatesProgress: Equatable, Sendable {
    var stage: DuplicatesStage = .listing
    var checked: UInt64 = 0
    var candidates: UInt64 = 0
    var read: UInt64 = 0
    var toRead: UInt64 = 0
}

/// One group whose copies stayed in a run, with core's reason (`KeeperChanged` when the keeper moved or changed after the scan).
struct DuplicatesSkippedGroup: Equatable, Sendable {
    let groupID: String
    let name: String
    let copies: Int
    let reason: FfiSkipReason?

    var line: String { DuplicatesCopy.skipped(name: name, copies: copies, why: DuplicatesCopy.why(reason)) }
}

/// What a move did, until the next scan: the figure in the Trash, the copies and groups moved, the groups skipped, Undo's ID.
struct DuplicatesRunSummary: Equatable, Sendable {
    let moveID: String?
    let movedCopies: Int
    let movedGroups: Int
    let freed: LargeFilesFigure
    let skipped: [DuplicatesSkippedGroup]
    /// Copies the run did not reach after Stop.
    let notAttempted: Int
    let stopped: Bool
    let totalCopies: Int
}

/// The Duplicates page's state (spec tiny-cli 2026-12-04-duplicates-page). Scan (on a click, never on open) → groups largest first,
/// each with its keeper and reason, nothing ticked → ticks → Move to Trash… → one confirmation naming the keepers → a move through
/// core's one preview, once → result, skipped groups, Undo. Core owns what is identical, the suggested keeper, what each copy frees and
/// every consent rule; this keeps the keepers, the ticks and the screen's phase, and hands core only IDs.
@MainActor @Observable
final class DuplicatesState {
    enum Phase: Equatable {
        case notScanned
        case scanning
        case results
        /// A scan found nothing to list.
        case empty
        /// The move's confirmation is open.
        case confirming
        case moving
        /// A move finished: the list is read-only until the next scan or Undo, except where `editsAfterMove` answers true (the board's sheet).
        case done
        case failed(message: String)
    }

    private(set) var phase: Phase = .notScanned
    /// The groups, largest first (what moving every extra copy frees); a group moved in part stays with the files left.
    private(set) var groups: [DuplicatesGroup] = []
    /// The groups with the copies another tool took still in them, so its Undo lists them again; `groups` is this without `away`.
    @ObservationIgnored private var listed: [DuplicatesGroup] = [] {
        didSet { showListed() }
    }
    /// What other tools took since the scan (`removedElsewhere`).
    @ObservationIgnored private var away = PathSet()
    /// The kind chip; nil is All. It only hides groups: ticks stay, and the hero and Move count every ticked group.
    private(set) var kind: DuplicatesKind?
    private(set) var progress = DuplicatesProgress()
    /// Groups that free nothing with their suggested keeper (R4), for the foot.
    private(set) var sharedGroups = 0
    private(set) var unreadableFolders: [String] = []
    private(set) var unreadFiles: [String] = []
    private(set) var filesChecked: UInt64 = 0
    /// Moving or undoing, or a preview or an evaluation being built: the buttons that start another operation are off.
    private(set) var isWorking = false
    /// A move or an Undo holds the shared action guard.
    private(set) var holdsActionGuard = false
    /// Copies done and copies to go while a move runs (core's `trash` progress).
    private(set) var moved: (done: Int, total: Int) = (0, 0)
    private(set) var stopping = false
    /// The latest move, until the next scan.
    private(set) var lastRun: DuplicatesRunSummary?
    /// Groups a run left with a warning mark, drawn first.
    private(set) var skippedGroups: Set<String> = []
    /// The groups whose copies stayed in the latest move, with why: the source of every row warning, so a later move that moved nothing
    /// shows its own and not the earlier move's.
    private(set) var skippedNow: [DuplicatesSkippedGroup] = []
    /// How many groups the last scan listed: an empty list with some was moved away, an empty list with none is a scan that found nothing.
    private(set) var foundGroups = 0
    private(set) var notice: String?
    private(set) var problem: String?
    /// The group whose copies the modal shows; nil while it is closed. A row click, › or Return opens it.
    private(set) var detailsGroup: String?
    /// The startup volume's free space, read once when a scan, a move or an Undo ends (never polled): the legend's `Free now`.
    private(set) var freeSpace: Int64?
    /// When the listed scan finished, this session; nil before one. The board sheet's `scanned <age>`.
    private(set) var scannedAt: Date?
    /// macOS refused TinySift's control of Finder when Empty Trash ran from the board's result line.
    private(set) var emptyTrashRefused = false

    /// The list stays editable after a move, and Undo keeps to the last move that left something in the Trash (widget-board D110). Set by
    /// `AppState` to the board's switch; off, the page's list is read-only after a move as before.
    @ObservationIgnored var editsAfterMove: () -> Bool = { false }

    /// A write on another screen holds core's gate alone and refuses this scan as busy. Set by `AppState`.
    @ObservationIgnored var writeElsewhere: () -> Bool = { false }
    /// Another feature's running scan, in the words the Move button shows; nil when none. Set by `AppState`.
    @ObservationIgnored var scanElsewhere: () -> String? = { nil }
    /// One read of the free space; scenes and checks set their own.
    @ObservationIgnored var readFreeSpace: () -> Int64? = { CleanDiskReading.startupVolume()?.free }
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var token: CancellationToken?
    @ObservationIgnored private let engine: any DuplicatesEngine
    @ObservationIgnored private let actions: ActionState
    @ObservationIgnored private let now: () -> Date
    /// What the page showed before a scan: Stop puts it back (R10).
    @ObservationIgnored private var beforeScan: (phase: Phase, groups: [DuplicatesGroup], root: String?, problem: String?)?
    /// The line a failed scan left over the earlier list, and that list's own line, so a second failure never repeats the first.
    @ObservationIgnored private var failedScan: (line: String, earlier: String?)?
    /// The groups as they were before the last move: Undo lists the copies it put back again.
    @ObservationIgnored private var beforeMove: [DuplicatesGroup] = []
    /// The copies the last move took (`group/member`) that Undo has not put back.
    @ObservationIgnored private var movedOut: Set<String> = []
    /// The preview whose confirmation is open: only it can run, and only once.
    private(set) var previewed: FfiDuplicatesPreview?

    /// Told the files a move of this page took and the ones its Undo put back, so every other list follows. Set by `AppState`.
    @ObservationIgnored var movedPaths: ([String]) -> Void = { _ in }
    @ObservationIgnored var returnedPaths: ([String]) -> Void = { _ in }

    init(engine: any DuplicatesEngine, actions: ActionState, now: @escaping () -> Date = Date.init) {
        self.engine = engine
        self.actions = actions
        self.now = now
    }

    var isScanning: Bool { phase == .scanning }
    /// A scan, a preview, a move or an Undo of this screen is running, or core still ends the scan Stop was pressed on.
    var isBusy: Bool { isScanning || isWorking || isEndingScan }
    /// The stopped scan core has not answered yet, by its generation, while the page shows what stood before it: core would refuse a
    /// move or an Undo as busy until then.
    private var endingScan: Int?
    var isEndingScan: Bool { endingScan != nil }
    /// Core holds its scan slot for this state: a scan runs, or a stopped rescan has not ended yet. A write elsewhere waits for it.
    var holdsSlot: Bool { isScanning || isEndingScan }
    /// The scan core runs for this state now, stopped or not; it ends when core has answered.
    var scanInCore: Task<Void, Never>? { holdsSlot ? inFlight : nil }
    @ObservationIgnored private var inFlight: Task<Void, Never>?
    /// The running scan stands over the last list, which stays on the page to look at only (D291).
    var keepsList: Bool {
        guard isScanning, !groups.isEmpty, let before = beforeScan, before.root == root else { return false }
        return Self.listing(before.phase)
    }

    private static func listing(_ phase: Phase) -> Bool {
        switch phase {
        case .results, .done, .empty: true
        case .notScanned, .scanning, .confirming, .moving, .failed: false
        }
    }

    /// The one write that runs is Homebrew's, which this scan may run beside (`AppState.scansBesideHomebrew`). A move still waits for it.
    @ObservationIgnored var runsBesideWrite: () -> Bool = { false }
    var scanBlocked: Bool { runsBesideWrite() ? isBusy : writeBlocked }
    /// A move and an Undo wait for every write and for this page's own work.
    var writeBlocked: Bool { isBusy || writeElsewhere() || actions.isRunning }
    /// A preview, a move or an Undo runs, or the confirmation is open: a folder's list stays on its page meanwhile.
    var holdsFolderPage: Bool { isWorking || previewed != nil }
    /// Rows take ticks and keeper changes only while the list is under review.
    var canEdit: Bool { (phase == .results || (phase == .done && editsAfterMove())) && !isWorking && !isEndingScan }

    // MARK: Scan

    /// The folder the scans list, from Storage (R1); nil for the whole home. Scan Again keeps it.
    private(set) var root: String?

    @discardableResult
    func scan() -> Task<Void, Never>? { scan(in: root) }

    /// An explicit scan of `folder` (nil: the whole home). The list on screen stays until the scan answers, so Stop keeps it.
    @discardableResult
    func scan(in folder: String?) -> Task<Void, Never>? {
        guard !scanBlocked, phase != .confirming, phase != .moving else { return nil }
        let earlierRoot = root
        root = folder == NSHomeDirectory() ? nil : folder
        supersede()
        let id = generation
        let token = CancellationToken()
        self.token = token
        let ownProblem = problem != nil && problem == failedScan?.line ? failedScan?.earlier : problem
        failedScan = nil
        beforeScan = (phase, listed, earlierRoot, ownProblem)
        phase = .scanning
        progress = DuplicatesProgress()
        problem = nil
        let engine = engine
        let asked = root
        let relay = ProgressRelay { update in Task { @MainActor [weak self] in self?.receive(update, for: id) } }
        let task = Task {
            do {
                let scan = try await engine.duplicatesScan(root: asked, token: token, progress: relay)
                if endingScan == id {
                    // Core had finished before Stop reached it and holds only the new list now, so the page shows that one: the ids of
                    // the list Stop gave back would no longer move anything.
                    endingScan = nil
                    root = asked
                } else if generation != id {
                    return
                }
                take(scan)
            } catch {
                if endingScan == id { endingScan = nil }
                guard generation == id else { return }
                if case .Cancelled = error as? FfiError { restoreBeforeScan(); return }
                if keepsList {
                    let message = Self.scanFailure(error)
                    restoreBeforeScan()
                    let earlier = problem
                    let line = [earlier, message == DuplicatesCopy.busyMessage ? message : LargeFilesState.rescanFailed(message)]
                        .compactMap { $0 }.joined(separator: "\n")
                    problem = line
                    failedScan = (line, earlier)
                    return
                }
                beforeScan = nil
                phase = .failed(message: Self.scanFailure(error))
            }
        }
        inFlight = task
        return task
    }

    /// Stop: the scan ends and keeps nothing; the list shown before stays (R10).
    func cancel() {
        guard isScanning else { return }
        if let before = beforeScan, Self.listing(before.phase) { endingScan = generation }
        supersede()
        restoreBeforeScan()
    }

    /// The folders to leave alone changed and core dropped its list: the page is as before a scan. A move's Undo is core's still, and stays.
    func forgetList() {
        guard !isBusy else { return }
        beforeScan = nil
        // An Undo then puts the copies back on disk and lists nothing: core has no scan to act on.
        beforeMove = []
        away = PathSet()
        listed = []
        detailsGroup = nil
        problem = nil
        scannedAt = nil
        phase = .notScanned
    }

    private func restoreBeforeScan() {
        let before = beforeScan
        beforeScan = nil
        listed = before?.groups ?? []
        problem = before?.problem
        // A first scan stopped keeps its folder for the next one.
        if let before, Self.listing(before.phase) { root = before.root }
        phase = before?.phase ?? .notScanned
        if phase == .scanning { phase = .notScanned }
    }

    private func take(_ scan: FfiDuplicatesScan) {
        beforeScan = nil
        away = PathSet()
        listed = scan.groups.map(DuplicatesGroup.init).sorted(by: Self.largestFirst)
        foundGroups = scan.groups.count
        kind = nil
        sharedGroups = Int(clamping: scan.sharedGroupCount)
        unreadableFolders = scan.unreadableFolders
        unreadFiles = scan.unreadFiles
        filesChecked = scan.filesChecked
        lastRun = nil
        skippedGroups = []
        skippedNow = []
        beforeMove = []
        movedOut = []
        notice = nil
        detailsGroup = nil
        emptyTrashRefused = false
        scannedAt = now()
        freeSpace = readFreeSpace()
        phase = groups.isEmpty ? .empty : .results
    }

    private static func largestFirst(_ a: DuplicatesGroup, _ b: DuplicatesGroup) -> Bool {
        a.extra != b.extra ? a.extra > b.extra : a.id < b.id
    }

    /// Groups a run left with a warning first, then the largest.
    private func rowOrder(_ a: DuplicatesGroup, _ b: DuplicatesGroup) -> Bool {
        let sa = skippedGroups.contains(a.id), sb = skippedGroups.contains(b.id)
        return sa != sb ? sa : Self.largestFirst(a, b)
    }

    // MARK: Other tools' moves

    private func showListed() {
        groups = away.isEmpty ? listed : listed.compactMap { $0.without(away: away) }.sorted(by: rowOrder)
    }

    /// Another tool took `paths`: the copies at or inside them leave the list, the ticks and every figure. Nothing is scanned.
    func removedElsewhere(paths: [String]) {
        away.insert(paths)
        let taken = PathSet(paths)
        // Ticks chosen against a keeper that is gone now do not carry over to another one, nor to a group that waits for the next scan.
        listed = listed.map { group in
            let gone = Set(group.members.filter { $0.isAway(taken) }.map(\.id))
            guard !gone.isEmpty else { return group }
            var group = group
            let ends = gone.contains(self.group(group.id)?.keeper ?? group.keeper) || group.without(away: away) == nil
            if ends { group.picked = [] } else { group.picked.subtract(gone) }
            return group
        }
        followAway()
    }

    /// Another tool's Undo put `paths` back: their copies are listed again, with no tick.
    func returnedElsewhere(paths: [String]) {
        away.remove(paths)
        showListed()
        followAway()
    }

    private func followAway() {
        if let detailsGroup, group(detailsGroup) == nil { self.detailsGroup = nil }
        if phase == .results, groups.isEmpty { phase = .empty }
        if phase == .empty, !groups.isEmpty { phase = .results }
    }

    private func receive(_ update: FfiProgress, for id: Int) {
        guard generation == id, isScanning, let stage = DuplicatesStage(operation: update.operation) else { return }
        progress.stage = stage
        switch stage {
        case .listing: progress.checked = max(progress.checked, update.completed)
        case .comparing: progress.candidates = update.total ?? update.completed
        case .reading:
            progress.read = update.completed
            progress.toRead = update.total ?? progress.toRead
        }
    }

    private func supersede() {
        generation += 1
        token?.cancel()
        token = nil
    }

    private static func scanFailure(_ error: any Error) -> String {
        if case .Busy = error as? FfiError { return DuplicatesCopy.busyMessage }
        return ActionCopy.describe(error)
    }

    // MARK: Chips

    /// The groups the chip shows.
    var visibleGroups: [DuplicatesGroup] { kind.map { kind in groups.filter { $0.kind == kind } } ?? groups }

    /// The chips with at least one group, in the mock's order; All always.
    var chips: [DuplicatesKind?] { [nil] + DuplicatesKind.allCases.filter { kind in groups.contains { $0.kind == kind } } }

    func count(of kind: DuplicatesKind?) -> Int { kind.map { kind in groups.filter { $0.kind == kind }.count } ?? groups.count }

    /// Ticked groups behind a chip the current filter hides; 0 on All, on the chip shown, and while the filter is All.
    func hiddenTicked(_ chip: DuplicatesKind?) -> Int {
        guard phase != .done || editsAfterMove(), let chip, let kind, chip != kind else { return 0 }
        return groups.filter { $0.kind == chip && $0.isTicked }.count
    }

    func show(_ kind: DuplicatesKind?) { self.kind = kind }

    var selectAllLabel: String { DuplicatesCopy.selectAll(kind) }

    /// The Select all control's state over the groups the chip shows.
    var selectAllTick: DuplicatesTick {
        let shown = visibleGroups.filter { !$0.tickable.isEmpty }
        if !shown.isEmpty, shown.allSatisfy({ $0.tick == .on }) { return .on }
        return shown.contains(where: \.isTicked) ? .mixed : .off
    }

    // MARK: Ticks (R6)

    func group(_ id: String) -> DuplicatesGroup? { groups.first { $0.id == id } }
    private func place(_ id: String) -> Int? { listed.firstIndex { $0.id == id } }

    /// A row's tick: every copy but the keeper, or none.
    func toggleGroup(_ id: String) {
        guard canEdit, let group = group(id), let index = place(id) else { return }
        listed[index].picked = group.isTicked ? [] : Set(group.tickable)
        refine([id])
    }

    /// The modal's foot tick: every copy but the keeper, or none.
    func setGroup(_ id: String, on: Bool) {
        guard canEdit, let group = group(id), let index = place(id) else { return }
        listed[index].picked = on ? Set(group.tickable) : []
        refine([id])
    }

    /// A copy's tick inside the group. A copy that frees nothing and the keeper never tick; a clone family whose keeper is outside it
    /// ticks together, since it frees one copy only when every member goes.
    func toggleCopy(_ member: String, in id: String) {
        guard canEdit, let group = group(id), let index = place(id) else { return }
        guard group.figures.tickable(member) else { return }
        let together = group.figures.together.contains(member) ? group.figures.together : [member]
        listed[index].picked = group.picked.contains(member) ? group.picked.subtracting(together) : group.picked.union(together)
        refine([id])
    }

    /// Select all: every group the chip shows, or none of them when they are all ticked already; a hand-unticked copy is reset only
    /// in those groups.
    func toggleSelectAll() {
        guard canEdit else { return }
        let on = selectAllTick != .on
        let picks = Dictionary(uniqueKeysWithValues: visibleGroups.map { ($0.id, on ? Set($0.tickable) : []) })
        listed = listed.map { group in
            var group = group
            if let picked = picks[group.id] { group.picked = picked }
            return group
        }
        refine(Array(picks.keys))
    }

    /// Asks core what the ticks of `ids` free, for the groups among them whose figure the local sum can miss (`asksCore`) and only those,
    /// never the whole list. The local sum shows at once; core's answer replaces it when it comes and still matches the ticks. A refusal
    /// leaves the local sum: the move's own preview counts again.
    private func refine(_ ids: [String]) {
        let wanted = Set(ids)
        let selections = groups.filter { wanted.contains($0.id) && $0.asksCore && !$0.picked.isEmpty }.map(\.selection)
        guard !selections.isEmpty else { return }
        let engine = engine
        Task { [weak self] in
            guard let answer = try? await engine.duplicatesEvaluate(selections) else { return }
            self?.take(answer, for: selections)
        }
    }

    private func take(_ answer: FfiDuplicatesEvaluation, for selections: [FfiDuplicatesSelection]) {
        for figure in answer.groups {
            guard let asked = selections.first(where: { $0.groupId == figure.groupId }),
                  let index = place(figure.groupId) else { continue }
            listed[index].core = DuplicatesCoreFigure(picked: Set(asked.memberIds), keeper: asked.keeperId, bytes: figure.freesBytes,
                                                      exact: figure.freesIsExact)
        }
    }

    // MARK: The group's modal

    /// › or Return on a row: the modal shows the group's copies. It opens on a finished run's read-only list too.
    func openDetails(_ id: String) {
        guard groups.contains(where: { $0.id == id }), phase != .scanning || keepsList, phase != .moving else { return }
        detailsGroup = id
    }

    func closeDetails() { detailsGroup = nil }

    var detailsShown: DuplicatesGroup? { detailsGroup.flatMap(group) }

    // MARK: Keeper (R5)

    /// Makes `member` the copy that stays. Core's figures for that keeper come back from `duplicates_evaluate`; the old keeper becomes
    /// an ordinary copy that stays unticked until the user ticks it, and the other ticks stay where they still can.
    @discardableResult
    func makeKeeper(_ member: String, in id: String) -> Task<Void, Never>? {
        guard canEdit, let group = group(id), group.keeper != member, group.members.contains(where: { $0.id == member }) else { return nil }
        // Core still lists a copy another tool took, and its figures go with the group once that one is back.
        let others = (listed.first { $0.id == id } ?? group).members.map(\.id).filter { $0 != member }
        let selection = FfiDuplicatesSelection(groupId: id, keeperId: member, memberIds: others)
        isWorking = true
        let engine = engine
        return Task {
            defer { isWorking = false }
            do {
                let evaluation = try await engine.duplicatesEvaluate([selection])
                guard let figures = evaluation.groups.first(where: { $0.groupId == id }),
                      let index = place(id) else { return }
                let old = group.keeper
                var next = listed[index]
                next.figures = DuplicatesFigures(keeper: member, evaluation: figures)
                var picked = next.picked.subtracting([member, old]).filter(next.figures.tickable)
                // A clone family moves whole or not at all.
                if !next.figures.together.isSubset(of: picked) { picked.subtract(next.figures.together) }
                next.picked = picked
                listed[index] = next
                problem = nil
                refine([id])
            } catch {
                problem = Self.refusal(error)
                if case .PreviewInvalid = error as? FfiError { outOfDate() }
            }
        }
    }

    // MARK: Figures (R7)

    var tickedGroups: [DuplicatesGroup] { groups.filter(\.isTicked) }
    var tickedCopies: Int { tickedGroups.reduce(0) { $0 + $1.picked.count } }
    /// What Move to Trash takes: every ticked group, shown or hidden.
    var tickedFigure: LargeFilesFigure {
        let ticked = tickedGroups
        return LargeFilesFigure(bytes: ticked.reduce(0) { $0 &+ $1.frees }, isExact: ticked.allSatisfy(\.isExact))
    }
    /// What the scan found in extra copies.
    var foundFigure: LargeFilesFigure {
        LargeFilesFigure(bytes: groups.reduce(0) { $0 &+ $1.extra }, isExact: groups.allSatisfy(\.isExact))
    }
    /// The hero's figure: what the scan found until a group is ticked, then what Move takes.
    var heroFigure: LargeFilesFigure { tickedGroups.isEmpty ? foundFigure : tickedFigure }
    var heroLabel: String { tickedGroups.isEmpty ? DuplicatesCopy.foundLabel : DuplicatesCopy.selectedLabel }
    var moveLabel: String { tickedGroups.isEmpty ? DuplicatesCopy.moveDisabled : DuplicatesCopy.move(tickedFigure.text) }
    var canMove: Bool { !tickedGroups.isEmpty && canEdit && !writeBlocked && scanElsewhere() == nil }

    // MARK: Move to Trash (R8)

    /// Move to Trash…: a fresh preview of exactly the ticked copies with their keepers, then `present` gets the confirmation naming the
    /// keepers. A copy a saved rule holds leaves the ticks and the confirmation.
    @discardableResult
    func requestMove(present: @escaping @MainActor (ConfirmationCopy, String) -> Void) -> Task<Void, Never>? {
        guard canMove else { return nil }
        return requestMove(of: tickedGroups, present: present)
    }

    /// The same for every extra copy of the groups `ids`, each keeping the copy its card names, whatever this page has ticked (Find space).
    func requestMove(allOf ids: Set<String>, present: @escaping @MainActor (ConfirmationCopy, String) -> Void) -> Task<Void, Never>? {
        let asked = groups.filter { ids.contains($0.id) }.map { group in
            var group = group
            group.picked = Set(group.tickable)
            return group
        }
        guard asked.count == ids.count, canEdit, !writeBlocked, scanElsewhere() == nil else { return nil }
        return requestMove(of: asked, present: present)
    }

    private func requestMove(of asked: [DuplicatesGroup], present: @escaping @MainActor (ConfirmationCopy, String) -> Void) -> Task<Void, Never>? {
        let selections = asked.map(\.selection)
        problem = nil
        isWorking = true
        let engine = engine
        return Task {
            defer { isWorking = false }
            do {
                let preview = try await engine.duplicatesPreview(selections)
                let held = Set(preview.heldIds)
                listed = listed.map { group in
                    var group = group
                    group.picked.subtract(held)
                    return group
                }
                guard !preview.items.isEmpty else {
                    problem = LargeFilesCopy.held
                    return
                }
                previewed = preview
                phase = .confirming
                let replaced = asked.filter { $0.keeperIsSuggested && $0.suggested != place($0.id).map { listed[$0].suggested } }.map(\.id)
                present(Self.confirmation(preview, suggestedHere: Set(replaced)), preview.previewId)
            } catch {
                problem = Self.refusal(error)
                if case .PreviewInvalid = error as? FfiError { outOfDate() }
            }
        }
    }

    /// The confirmation for a preview: its copies, its figure, the keeper of each group it moves from. In the groups of `suggestedHere`
    /// the page suggested the keeper, as core's own had gone.
    static func confirmation(_ preview: FfiDuplicatesPreview, suggestedHere: Set<String> = []) -> ConfirmationCopy {
        let moving = Set(preview.items.map(\.groupId))
        let keepers = preview.keepers.filter { moving.contains($0.groupId) }
        return .duplicates(copies: Set(preview.items.map { "\($0.groupId)/\($0.memberId)" }).count,
                           figure: LargeFilesFigure(bytes: preview.freesBytes, isExact: preview.freesIsExact).text,
                           groups: moving.count, keepers: keepers.map(\.path), suggested: keepers.filter { $0.suggested || suggestedHere.contains($0.groupId) }.count)
    }

    /// Maps the confirmation once. A confirmed preview moves exactly its copies; a cancelled one is dropped unspent.
    @discardableResult
    func finishConfirmation(_ confirmed: Bool, previewId: String) -> Task<Void, Never>? {
        guard let preview = previewed, preview.previewId == previewId else { return nil }
        previewed = nil
        phase = .results
        guard confirmed else { return nil }
        if let scan = scanElsewhere() { problem = ActionCopy.waitsForScan(scan); return nil }
        let copies = Set(preview.items.map { "\($0.groupId)/\($0.memberId)" }).count
        let marker = UUID()
        let planned = preview.items.flatMap { [$0.path] + $0.otherLinks }.map { PlannedRemoval(path: $0) }
        guard actions.beginTracked(marker, summary: "Move \(DuplicatesCopy.copies(copies)) to the Trash", items: planned) else {
            problem = actions.notice?.text ?? ActionCopy.busy.text
            return nil
        }
        let engine = engine
        let token = CancellationToken()
        self.token = token
        isWorking = true
        holdsActionGuard = true
        phase = .moving
        moved = (0, copies)
        notice = nil
        problem = nil
        let relay = ProgressRelay { update in
            Task { @MainActor [weak self] in
                guard let self, phase == .moving, update.operation == "trash" else { return }
                // An estimate: core's `trash` progress counts links, not copies, so the copies done are its share of the links scaled to
                // the copies. A copy with several links is counted once it is through, and the figure never passes the copies.
                let total = max(update.total ?? 0, 1)
                moved.done = min(copies, Int(clamping: update.completed * UInt64(copies) / total))
            }
        }
        return Task {
            defer { actions.endTracked(marker); isWorking = false; holdsActionGuard = false; stopping = false }
            do {
                let report = try await engine.duplicatesMove(preview.previewId, token: token, progress: relay)
                apply(report)
                movedPaths(report.results.filter { $0.outcome == .movedToTrash }.map(\.path))
                actions.onRemoved(BoardRemoval(tile: AppState.Screen.duplicates.rawValue, moved: report.bytesMovedToTrash,
                                               wentWrong: report.failedCount > 0 || report.skippedCount > 0 || report.stopped != nil))
            } catch let error as FfiError {
                phase = .results
                problem = Self.refusal(error)
                if case .PreviewInvalid = error { outOfDate() }
            } catch {
                phase = .results
                actions.post(ActionCopy.unknownOutcome("Move \(DuplicatesCopy.copies(copies)) to the Trash"))
                problem = DuplicatesCopy.unknownOutcome
            }
        }
    }

    /// Stop while moving: core finishes the file in flight and attempts no other.
    func stopMove() {
        guard phase == .moving, holdsActionGuard, !stopping else { return }
        stopping = true
        token?.cancel()
    }

    /// The last move ended before its last copy.
    private(set) var stoppedEarly = false

    private func apply(_ report: FfiDuplicatesMoveReport) {
        let before = listed
        // Core lists a copy no more once any one of its links reached the Trash and refuses a selection that names it, so a partly moved
        // copy leaves the list here too; a copy none of whose links moved stays listed.
        var outcomes: [String: [FfiItemOutcome]] = [:]
        for result in report.results { outcomes["\(result.groupId)/\(result.memberId)", default: []].append(result.outcome) }
        var gone: [String: Set<String>] = [:]
        var stayed: [String: (count: Int, reason: FfiSkipReason?)] = [:]
        var notAttempted = 0
        for (key, results) in outcomes {
            let parts = key.split(separator: "/", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            if results.contains(.movedToTrash) {
                gone[parts[0], default: []].insert(parts[1])
            } else if results.contains(.notAttempted) {
                notAttempted += 1
            } else {
                let reason = results.lazy.compactMap { outcome -> FfiSkipReason? in
                    if case .skipped(let reason, _) = outcome { return reason }
                    return nil
                }.first
                let before = stayed[parts[0]]
                stayed[parts[0]] = ((before?.count ?? 0) + 1, before?.reason ?? reason)
            }
        }
        let skipped = groups.compactMap { group -> DuplicatesSkippedGroup? in
            guard let stay = stayed[group.id] else { return nil }
            return DuplicatesSkippedGroup(groupID: group.id, name: group.name, copies: stay.count, reason: stay.reason)
        }
        let left = listed.compactMap { group -> DuplicatesGroup? in
            var group = group
            group.picked = []
            guard let out = gone[group.id], !out.isEmpty else { return group }
            group.figures = group.figures.without(out)
            group.members.removeAll { out.contains($0.id) }
            return group.members.count > 1 ? group : nil
        }
        skippedGroups = Set(skipped.map(\.groupID))
        skippedNow = skipped
        listed = left.sorted(by: rowOrder)
        let movedCopies = gone.values.reduce(0) { $0 + $1.count }
        // Core replaces its Undo only with a move that left a link in the Trash. A later move that left none keeps the earlier move's
        // Undo, so what Undo lists again stays that move's.
        let keepsEarlierUndo = editsAfterMove() && report.moveId == nil && movedCopies == 0 && lastRun?.moveID != nil
        if !keepsEarlierUndo {
            beforeMove = before
            movedOut = Set(gone.flatMap { group, members in members.map { "\(group)/\($0)" } })
        }
        let summary = DuplicatesRunSummary(
            moveID: report.moveId, movedCopies: movedCopies, movedGroups: gone.count,
            freed: LargeFilesFigure(bytes: report.bytesMovedToTrash, isExact: !report.bytesMovedIsUpperBound),
            skipped: skipped, notAttempted: notAttempted, stopped: report.stopped != nil, totalCopies: moved.total)
        if movedCopies > 0 || (editsAfterMove() && report.moveId != nil) { lastRun = summary }
        emptyTrashRefused = false
        if let open = detailsGroup, !groups.contains(where: { $0.id == open }) { detailsGroup = nil }
        freeSpace = readFreeSpace()
        phase = .done
        notice = movedCopies > 0
            ? DuplicatesCopy.moved(figure: summary.freed.text, copies: movedCopies, groups: gone.count) : DuplicatesCopy.nothingMoved
        stoppedEarly = summary.stopped
        if summary.stopped { notice = DuplicatesCopy.stoppedRun(moved: movedCopies, of: moved.total) }
        problem = skipped.isEmpty ? nil : skipped.map(\.line).joined(separator: "\n")
    }

    // MARK: Undo (R9)

    var canUndo: Bool { lastRun?.moveID != nil && !isBusy && !actions.isRunning && scanElsewhere() == nil }

    /// Puts the last move's copies back; each copy whose links are all back is listed again, with no tick.
    @discardableResult
    func undo() -> Task<Void, Never>? {
        guard canUndo, let run = lastRun, let moveID = run.moveID else { return nil }
        let marker = UUID()
        guard actions.beginTracked(marker, summary: "Put \(DuplicatesCopy.copies(run.movedCopies)) back from the Trash") else {
            problem = actions.notice?.text ?? ActionCopy.busy.text
            return nil
        }
        isWorking = true
        holdsActionGuard = true
        let engine = engine
        return Task {
            defer { actions.endTracked(marker); isWorking = false; holdsActionGuard = false }
            do {
                let report = try await engine.duplicatesUndo(moveID)
                var linksOut: [String: Bool] = [:]
                for result in report.results {
                    let key = "\(result.groupId)/\(result.memberId)"
                    linksOut[key] = (linksOut[key] ?? false) || result.outcome != .restored
                }
                let back = Set(linksOut.filter { !$0.value }.keys)
                let picks = restore(back)
                returnedPaths(report.results.filter { $0.outcome == .restored }.map(\.path))
                let unkept = await keepAgain(picks)
                emptyTrashRefused = false
                lastRun = linksOut.values.contains(true) ? run : nil
                notice = DuplicatesCopy.undone(back.count, stayed: linksOut.values.filter { $0 }.count)
                problem = unkept.isEmpty ? nil : unkept.joined(separator: "\n")
                partlyUndone = lastRun == nil ? nil : (notice: notice, afterEmptying: DuplicatesCopy.undone(back.count, stayed: 0))
            } catch {
                problem = Self.refusal(error)
            }
        }
    }

    /// Lists again the copies Undo put back, from the groups as they were before the move. Where the list could be edited after the move,
    /// a group the move never touched stays as it is now, and a touched group's later keeper is returned for `keepAgain`.
    private func restore(_ back: Set<String>) -> [String: String] {
        let current = editsAfterMove() ? Dictionary(uniqueKeysWithValues: listed.map { ($0.id, $0) }) : [:]
        let touched = Set(movedOut.map { String($0.prefix(while: { $0 != "/" })) })
        var picks: [String: String] = [:]
        movedOut.subtract(back)
        guard phase != .notScanned else { return [:] }
        var restored: [DuplicatesGroup] = []
        for before in beforeMove {
            if let now = current[before.id] {
                guard touched.contains(before.id) else {
                    var kept = now
                    kept.picked = []
                    restored.append(kept)
                    continue
                }
                if now.keeper != before.keeper { picks[before.id] = now.keeper }
            }
            var group = before
            group.picked = []
            group.members = before.members.filter { !movedOut.contains("\(before.id)/\($0.id)") }
            let left = Set(before.members.map(\.id)).subtracting(group.members.map(\.id))
            group.figures = before.figures.without(left)
            if group.members.count > 1 { restored.append(group) }
        }
        skippedGroups = []
        skippedNow = []
        listed = restored.sorted(by: Self.largestFirst)
        freeSpace = readFreeSpace()
        phase = groups.isEmpty ? .empty : .results
        return picks
    }

    /// The copies the user chose to keep after the move, asked of core again now that Undo listed their groups as they were before it. A
    /// refusal leaves the group on its earlier keeper, unticked, and is returned in words: a kept copy never changes back unsaid.
    private func keepAgain(_ picks: [String: String]) async -> [String] {
        var unkept: [String] = []
        for (id, member) in picks {
            guard let group = listed.first(where: { $0.id == id }), group.keeper != member, group.members.contains(where: { $0.id == member }) else { continue }
            let selection = FfiDuplicatesSelection(groupId: id, keeperId: member, memberIds: group.members.map(\.id).filter { $0 != member })
            let evaluation = try? await engine.duplicatesEvaluate([selection])
            guard let index = place(id) else { continue }
            guard let figures = evaluation?.groups.first(where: { $0.groupId == id }) else {
                unkept.append(DuplicatesCopy.keepLost(name: listed[index].name))
                continue
            }
            listed[index].figures = DuplicatesFigures(keeper: member, evaluation: figures)
        }
        return unkept.sorted()
    }

    /// Empty Trash from the board's result line stopped on macOS refusing Finder Automation: the line stays and says so.
    func noteEmptyTrashRefused() { emptyTrashRefused = true }

    /// A Clean elsewhere emptied the Trash (`AppState.trashEmptied(by:)`): nothing is left there to put back or to empty, so Undo and
    /// Empty Trash end as they do once an Undo put every copy back. The line stays, with the groups that stayed and why.
    func trashEmptied() {
        guard let run = lastRun else { return }
        if notice == DuplicatesCopy.moved(figure: run.freed.text, copies: run.movedCopies, groups: run.movedGroups) {
            notice = DuplicatesCopy.emptied(copies: run.movedCopies, groups: run.movedGroups)
            if problem == nil { settledNotice = notice }
        } else if let undone = partlyUndone, notice == undone.notice {
            // An Undo that left copies in the Trash said so: they are gone from there now.
            notice = undone.afterEmptying
            if problem == nil { settledNotice = notice }
        }
        partlyUndone = nil
        lastRun = nil
        emptyTrashRefused = false
    }

    /// The notice of a run that left nothing behind, once its Trash was emptied.
    @ObservationIgnored private var settledNotice: String?
    /// What an Undo that left copies in the Trash said, and what stays true of it once the Trash is emptied.
    @ObservationIgnored private var partlyUndone: (notice: String?, afterEmptying: String)?

    /// Empty Trash on the sheet emptied the Trash. The sheet then says what that freed, so a run's line ends unless
    /// it says what stayed or that the run was stopped.
    func trashEmptiedHere() {
        guard problem != nil || notice != settledNotice else { return dismissNotice() }
    }

    /// Dismisses the run's notice; Undo goes with it.
    func dismissNotice() {
        guard !isWorking else { return }
        lastRun = nil
        notice = nil
        problem = nil
        emptyTrashRefused = false
        if phase == .done { phase = groups.isEmpty ? .empty : .results }
    }

    private func outOfDate() {
        detailsGroup = nil
        away = PathSet()
        listed = []
        phase = .notScanned
    }

    private static func refusal(_ error: any Error) -> String {
        guard let error = error as? FfiError else { return ActionCopy.describe(error) }
        if case .PreviewInvalid = error { return DuplicatesCopy.outOfDate }
        if case .ProtectionChanged = error { return "The list of kept paths changed. Nothing was moved; scan again to review it." }
        return "Nothing was moved. \(ActionCopy.describe(error))"
    }
}

extension DuplicatesFigures {
    /// The same group with `gone` no longer listed (moved): what the rest frees with the same keeper.
    func without(_ gone: Set<String>) -> DuplicatesFigures {
        let left = copies.filter { !gone.contains($0.key) }
        let lost = frees(gone)
        return DuplicatesFigures(keeper: keeper, copies: left, all: all > lost ? all - lost : 0, exact: exact)
    }

    /// The same group with `gone` taken, its keeper among them, and `next` staying. Only for copies that each free their own size: with
    /// clones or links in the group, core alone knows what the rest frees (`DuplicatesGroup.asksCore`).
    func keeping(_ next: String, without gone: Set<String>) -> DuplicatesFigures {
        let left = copies.filter { !gone.contains($0.key) }
        return DuplicatesFigures(keeper: next, copies: left, all: left.filter { $0.key != next }.values.reduce(UInt64(0)) { $0 &+ $1.frees }, exact: exact)
    }
}

