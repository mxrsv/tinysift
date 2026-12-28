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
    /// Share Space's preview and run (`ShareSpaceSwitch`): every copy keeps its place as a clone of the file it equals.
    func duplicatesSharePreview(_ selections: [FfiDuplicatesSelection]) async throws -> FfiDuplicatesSharePreview
    func duplicatesShare(_ previewId: String, token: CancellationToken, progress: any ProgressListener) async throws -> FfiDuplicatesShareReport
    /// Files a stopped Share Space run left beside the user's own.
    func duplicatesInterruptedShares() async throws -> [FfiInterruptedShare]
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

    func duplicatesSharePreview(_ selections: [FfiDuplicatesSelection]) async throws -> FfiDuplicatesSharePreview {
        try await base.duplicatesSharePreview(selections)
    }

    func duplicatesShare(_ previewId: String, token: CancellationToken, progress: any ProgressListener) async throws -> FfiDuplicatesShareReport {
        try await base.duplicatesShare(previewId, token: token, progress: progress)
    }

    func duplicatesInterruptedShares() async throws -> [FfiInterruptedShare] { try await base.duplicatesInterruptedShares() }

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
    /// Core's suggested keeper and the K1 rule that chose it.
    let suggested: String
    let suggestedReason: String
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
        /// Share Space replaces the ticked copies with clones; the list comes back under review when it ends.
        case sharing
        /// A move finished: the list is read-only until the next scan or Undo, except where `editsAfterMove` answers true (the board's sheet).
        case done
        case failed(message: String)
    }

    private(set) var phase: Phase = .notScanned
    /// The groups, largest first (what moving every extra copy frees); a group moved in part stays with the files left.
    private(set) var groups: [DuplicatesGroup] = []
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
    /// The segment picked on the sheet; `action` is what holds.
    private(set) var chosenAction: DuplicatesAction = .moveToTrash
    /// The Share Space run in flight; nil otherwise.
    private(set) var sharing: DuplicatesShareRun?
    /// The latest Share Space run, or why it did not start, until Done, the next run or the next scan.
    private(set) var shareResult: DuplicatesShareResult?
    /// Files an earlier Share Space run left beside the user's own and that are still there.
    private(set) var interruptedShares: [FfiInterruptedShare] = []

    /// The list stays editable after a move, and Undo keeps to the last move that left something in the Trash (widget-board D110). Set by
    /// `AppState` to the board's switch; off, the page's list is read-only after a move as before.
    @ObservationIgnored var editsAfterMove: () -> Bool = { false }

    /// A write on another screen holds core's gate alone and refuses this scan as busy. Set by `AppState`.
    @ObservationIgnored var writeElsewhere: () -> Bool = { false }
    /// Another feature's running scan, in the words the Move button shows; nil when none. Set by `AppState`.
    @ObservationIgnored var scanElsewhere: () -> String? = { nil }
    /// The copies a Share Space run turned into clones, for the list of the other scope (`forget(sharedElsewhere:)`). Set by `AppState`.
    @ObservationIgnored var sharedPaths: (Set<String>) -> Void = { _ in }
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
    private var previewed: FfiDuplicatesPreview?
    /// The same for Share Space's confirmation; at most one of the two is set.
    private var previewedShare: FfiDuplicatesSharePreview?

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
        case .notScanned, .scanning, .confirming, .moving, .sharing, .failed: false
        }
    }

    /// The one write that runs is Homebrew's, which this scan may run beside (`AppState.scansBesideHomebrew`). A move still waits for it.
    @ObservationIgnored var runsBesideWrite: () -> Bool = { false }
    var scanBlocked: Bool { runsBesideWrite() ? isBusy : writeBlocked }
    /// A move and an Undo wait for every write and for this page's own work.
    var writeBlocked: Bool { isBusy || writeElsewhere() || actions.isRunning }
    /// A preview, a move or an Undo runs, or the confirmation is open: a folder's list stays on its page meanwhile.
    var holdsFolderPage: Bool { isWorking || previewed != nil || previewedShare != nil }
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
        guard !scanBlocked, phase != .confirming, phase != .moving, phase != .sharing else { return nil }
        let earlierRoot = root
        root = folder == NSHomeDirectory() ? nil : folder
        supersede()
        let id = generation
        let token = CancellationToken()
        self.token = token
        let ownProblem = problem != nil && problem == failedScan?.line ? failedScan?.earlier : problem
        failedScan = nil
        beforeScan = (phase, groups, earlierRoot, ownProblem)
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

    private func restoreBeforeScan() {
        let before = beforeScan
        beforeScan = nil
        groups = before?.groups ?? []
        problem = before?.problem
        // A first scan stopped keeps its folder for the next one.
        if let before, Self.listing(before.phase) { root = before.root }
        phase = before?.phase ?? .notScanned
        if phase == .scanning { phase = .notScanned }
    }

    private func take(_ scan: FfiDuplicatesScan) {
        beforeScan = nil
        groups = scan.groups.map(DuplicatesGroup.init).sorted(by: Self.largestFirst)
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
        shareResult = nil
        scannedAt = now()
        freeSpace = readFreeSpace()
        phase = groups.isEmpty ? .empty : .results
    }

    private static func largestFirst(_ a: DuplicatesGroup, _ b: DuplicatesGroup) -> Bool {
        a.extra != b.extra ? a.extra > b.extra : a.id < b.id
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

    /// A row's tick: every copy but the keeper, or none.
    func toggleGroup(_ id: String) {
        guard canEdit, let index = groups.firstIndex(where: { $0.id == id }) else { return }
        let group = groups[index]
        groups[index].picked = group.isTicked ? [] : Set(group.tickable)
        refine([id])
    }

    /// The modal's foot tick: every copy but the keeper, or none.
    func setGroup(_ id: String, on: Bool) {
        guard canEdit, let index = groups.firstIndex(where: { $0.id == id }) else { return }
        groups[index].picked = on ? Set(groups[index].tickable) : []
        refine([id])
    }

    /// A copy's tick inside the group. A copy that frees nothing and the keeper never tick; a clone family whose keeper is outside it
    /// ticks together, since it frees one copy only when every member goes.
    func toggleCopy(_ member: String, in id: String) {
        guard canEdit, let index = groups.firstIndex(where: { $0.id == id }) else { return }
        let group = groups[index]
        guard group.figures.tickable(member) else { return }
        let together = group.figures.together.contains(member) ? group.figures.together : [member]
        if group.picked.contains(member) { groups[index].picked.subtract(together) } else { groups[index].picked.formUnion(together) }
        refine([id])
    }

    /// Select all: every group the chip shows, or none of them when they are all ticked already; a hand-unticked copy is reset only
    /// in those groups.
    func toggleSelectAll() {
        guard canEdit else { return }
        let shown = Set(visibleGroups.map(\.id))
        let on = selectAllTick != .on
        for index in groups.indices where shown.contains(groups[index].id) {
            groups[index].picked = on ? Set(groups[index].tickable) : []
        }
        refine(Array(shown))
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
                  let index = groups.firstIndex(where: { $0.id == figure.groupId }) else { continue }
            groups[index].core = DuplicatesCoreFigure(picked: Set(asked.memberIds), keeper: asked.keeperId, bytes: figure.freesBytes,
                                                      exact: figure.freesIsExact)
        }
    }

    // MARK: The group's modal

    /// › or Return on a row: the modal shows the group's copies. It opens on a finished run's read-only list too.
    func openDetails(_ id: String) {
        guard groups.contains(where: { $0.id == id }), phase != .scanning || keepsList, phase != .moving, phase != .sharing else { return }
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
        let others = group.members.map(\.id).filter { $0 != member }
        let selection = FfiDuplicatesSelection(groupId: id, keeperId: member, memberIds: others)
        isWorking = true
        let engine = engine
        return Task {
            defer { isWorking = false }
            do {
                let evaluation = try await engine.duplicatesEvaluate([selection])
                guard let figures = evaluation.groups.first(where: { $0.groupId == id }),
                      let index = groups.firstIndex(where: { $0.id == id }) else { return }
                let old = groups[index].keeper
                var next = groups[index]
                next.figures = DuplicatesFigures(keeper: member, evaluation: figures)
                var picked = next.picked.subtracting([member, old]).filter(next.figures.tickable)
                // A clone family moves whole or not at all.
                if !next.figures.together.isSubset(of: picked) { picked.subtract(next.figures.together) }
                next.picked = picked
                groups[index] = next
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
        let selections = tickedGroups.map(\.selection)
        problem = nil
        isWorking = true
        let engine = engine
        return Task {
            defer { isWorking = false }
            do {
                let preview = try await engine.duplicatesPreview(selections)
                let held = Set(preview.heldIds)
                for index in groups.indices { groups[index].picked.subtract(held) }
                guard !preview.items.isEmpty else {
                    problem = LargeFilesCopy.held
                    return
                }
                previewed = preview
                phase = .confirming
                present(Self.confirmation(preview), preview.previewId)
            } catch {
                problem = Self.refusal(error)
                if case .PreviewInvalid = error as? FfiError { outOfDate() }
            }
        }
    }

    /// The confirmation for a preview: its copies, its figure, the keeper of each group it moves from.
    static func confirmation(_ preview: FfiDuplicatesPreview) -> ConfirmationCopy {
        let moving = Set(preview.items.map(\.groupId))
        let keepers = preview.keepers.filter { moving.contains($0.groupId) }
        return .duplicates(copies: Set(preview.items.map { "\($0.groupId)/\($0.memberId)" }).count,
                           figure: LargeFilesFigure(bytes: preview.freesBytes, isExact: preview.freesIsExact).text,
                           groups: moving.count, keepers: keepers.map(\.path), suggested: keepers.filter(\.suggested).count)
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
        guard actions.beginTracked(marker, summary: "Move \(DuplicatesCopy.copies(copies)) to the Trash") else {
            problem = actions.notice?.text ?? ActionCopy.busy.text
            return nil
        }
        let engine = engine
        let token = CancellationToken()
        self.token = token
        isWorking = true
        holdsActionGuard = true
        phase = .moving
        shareResult = nil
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
                actions.onRemoved(BoardRemoval(tile: AppState.Screen.duplicates.rawValue, moved: report.bytesMovedToTrash))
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

    private func apply(_ report: FfiDuplicatesMoveReport) {
        let before = groups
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
        groups = groups.compactMap { group in
            var group = group
            group.picked = []
            guard let out = gone[group.id], !out.isEmpty else { return group }
            group.figures = group.figures.without(out)
            group.members.removeAll { out.contains($0.id) }
            return group.members.count > 1 ? group : nil
        }
        skippedGroups = Set(skipped.map(\.groupID))
        skippedNow = skipped
        groups.sort { a, b in
            let sa = skippedGroups.contains(a.id), sb = skippedGroups.contains(b.id)
            return sa != sb ? sa : Self.largestFirst(a, b)
        }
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
        if summary.stopped { notice = DuplicatesCopy.stoppedRun(moved: movedCopies, of: moved.total) }
        problem = skipped.isEmpty ? nil : skipped.map(\.line).joined(separator: "\n")
    }

    // MARK: Share Space

    /// What the sheet's button does with the ticks; always Move to Trash while the switch is off.
    var action: DuplicatesAction { ShareSpaceSwitch.isOn ? chosenAction : .moveToTrash }
    /// The segments wait while a scan, a run or a confirmation is up.
    var canChoose: Bool { !isBusy && phase != .confirming }

    /// Picks what the button does. The ticks stay: both actions take the same copies.
    func choose(_ action: DuplicatesAction) {
        guard canChoose else { return }
        chosenAction = action
    }

    /// Share Space…: a fresh preview of exactly the ticked copies, then `present` gets its confirmation. A copy a saved rule holds, or
    /// one with another hard link, leaves the ticks and the confirmation.
    @discardableResult
    func requestShare(present: @escaping @MainActor (ConfirmationCopy, String) -> Void) -> Task<Void, Never>? {
        guard action == .shareSpace, canMove else { return nil }
        let selections = tickedGroups.map(\.selection)
        shareResult = nil
        isWorking = true
        let engine = engine
        return Task {
            defer { isWorking = false }
            do {
                let preview = try await engine.duplicatesSharePreview(selections)
                let out = Set(preview.heldIds).union(preview.hardLinkedIds)
                for index in groups.indices { groups[index].picked.subtract(out) }
                guard !preview.items.isEmpty else {
                    shareResult = .refused(preview.hardLinkedIds.isEmpty ? LargeFilesCopy.held : DuplicatesShareCopy.hardLinked)
                    return
                }
                // A clone family that one held or linked member keeps from going whole frees nothing.
                guard preview.sharesBytes > 0 else { shareResult = .refused(DuplicatesShareCopy.freesNothing); return }
                previewedShare = preview
                phase = .confirming
                present(.shareSpace(preview), preview.previewId)
            } catch {
                refuseShare(error)
            }
        }
    }

    /// Maps the confirmation once. A confirmed preview shares exactly its copies; a cancelled one is dropped unspent.
    @discardableResult
    func finishShareConfirmation(_ confirmed: Bool, previewId: String) -> Task<Void, Never>? {
        guard let preview = previewedShare, preview.previewId == previewId else { return nil }
        previewedShare = nil
        phase = .results
        guard confirmed else { return nil }
        if let scan = scanElsewhere() { shareResult = .refused(ActionCopy.waitsForScan(scan)); return nil }
        let summary = DuplicatesShareCopy.summary(preview.items.count)
        let marker = UUID()
        guard actions.beginTracked(marker, summary: summary) else {
            shareResult = .refused(actions.notice?.text ?? ActionCopy.busy.text)
            return nil
        }
        let engine = engine
        let token = CancellationToken()
        self.token = token
        isWorking = true
        holdsActionGuard = true
        phase = .sharing
        sharing = DuplicatesShareRun(items: preview.items.map { item in
            DuplicatesShareRun.Item(groupID: item.groupId, bytes: group(item.groupId)?.figures.share(item.memberId) ?? 0)
        })
        let relay = ProgressRelay { update in
            Task { @MainActor [weak self] in
                guard let self, phase == .sharing, update.operation == "share", let run = sharing else { return }
                sharing?.done = min(run.items.count, max(run.done, Int(clamping: update.completed)))
            }
        }
        return Task {
            defer { actions.endTracked(marker); isWorking = false; holdsActionGuard = false; stopping = false; sharing = nil }
            do {
                apply(try await engine.duplicatesShare(preview.previewId, token: token, progress: relay))
                sharing = nil
            } catch let error as FfiError {
                phase = .results
                sharing = nil
                refuseShare(error)
            } catch {
                phase = .results
                sharing = nil
                actions.post(ActionCopy.unknownOutcome(summary))
                shareResult = .refused(DuplicatesShareCopy.unknownOutcome)
            }
            await readInterruptedShares()
        }
    }

    /// Stop while sharing: core gives up the copy being compared, or ends the one being replaced, and starts no other.
    func stopShare() {
        guard phase == .sharing, holdsActionGuard, !stopping else { return }
        stopping = true
        token?.cancel()
    }

    /// A shared copy leaves the list: it frees nothing any more. The rest stays with the ticks off.
    private func apply(_ report: FfiDuplicatesShareReport) {
        let result = DuplicatesShareResult(report: report) { id in self.group(id)?.name ?? "" }
        var shared: [String: Set<String>] = [:]
        for copy in report.results where copy.replaced { shared[copy.groupId, default: []].insert(copy.memberId) }
        // The files they share with are clones now too.
        let paths = Set(report.results.filter(\.replaced).map(\.path)).union(shared.keys.compactMap { group($0)?.keeperMember?.path })
        groups = groups.compactMap { group in
            var group = group
            group.picked = []
            guard let out = shared[group.id] else { return group }
            group.figures = group.figures.without(out)
            group.members.removeAll { out.contains($0.id) }
            return group.members.count > 1 ? group : nil
        }
        forgetShared(shared)
        sharedPaths(paths)
        shareResult = result
        skippedNow = []
        skippedGroups = Set(result.unshared.map(\.groupID))
        groups.sort { a, b in
            let sa = skippedGroups.contains(a.id), sb = skippedGroups.contains(b.id)
            return sa != sb ? sa : Self.largestFirst(a, b)
        }
        if let open = detailsGroup, !groups.contains(where: { $0.id == open }) { detailsGroup = nil }
        freeSpace = readFreeSpace()
        phase = groups.isEmpty ? .empty : .results
    }

    /// The list of another scope (the home's beside a folder's) was scanned before `paths` became clones: its groups that hold one count
    /// space that is shared now, so they leave until the next scan.
    func forget(sharedElsewhere paths: Set<String>) {
        func holds(_ group: DuplicatesGroup) -> Bool { group.members.contains { paths.contains($0.path) } }
        beforeMove.removeAll(where: holds)
        beforeScan?.groups.removeAll(where: holds)
        guard groups.contains(where: holds) else { return }
        groups.removeAll(where: holds)
        if let open = detailsGroup, !groups.contains(where: { $0.id == open }) { detailsGroup = nil }
        if groups.isEmpty, phase == .results || phase == .done { phase = .empty }
    }

    /// An earlier move's Undo lists its groups as they were before it, so the copies shared since leave that list too. A group the move
    /// took nothing from stays as it is listed now. One it did, whose file to keep was shared since, is not listed again; its files still
    /// come back from the Trash.
    private func forgetShared(_ shared: [String: Set<String>]) {
        let touched = Set(movedOut.map { String($0.prefix(while: { $0 != "/" })) })
        beforeMove = beforeMove.compactMap { before in
            guard let out = shared[before.id] else { return before }
            guard touched.contains(before.id) else { return group(before.id) }
            guard !out.contains(before.keeper) else { return nil }
            var group = before
            group.figures = before.figures.without(out)
            group.members.removeAll { out.contains($0.id) }
            return group.members.count > 1 ? group : nil
        }
    }

    /// Why this group's copies stayed in the latest run, for its row; nil when they did not.
    func stayedLine(_ id: String) -> String? {
        guard skippedGroups.contains(id) else { return nil }
        return skippedNow.first { $0.groupID == id }?.line ?? shareResult?.unshared.first { $0.groupID == id }?.line
    }

    /// Done on Share Space's result line, its only way out. An earlier move's line and Undo stay.
    func dismissShare() {
        guard !isWorking else { return }
        shareResult = nil
        if skippedNow.isEmpty { skippedGroups = [] }
    }

    /// Reads which files a stopped run left; an answer that does not come leaves the notice as it was. Not while a run is on in either
    /// scope: the file it is working on is not left behind.
    func readInterruptedShares() async {
        guard ShareSpaceSwitch.isOn, sharing == nil, !writeElsewhere(), let left = try? await engine.duplicatesInterruptedShares() else { return }
        interruptedShares = left
    }

    private func refuseShare(_ error: any Error) {
        if case .PreviewInvalid = error as? FfiError {
            outOfDate()
            shareResult = .refused(DuplicatesShareCopy.outOfDate)
        } else if case .ProtectionChanged = error as? FfiError {
            shareResult = .refused("The list of kept paths changed. Nothing was changed; scan again to review it.")
        } else {
            shareResult = .refused("\(DuplicatesShareCopy.nothingChanged) \(ActionCopy.describe(error))")
        }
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
        let current = editsAfterMove() ? Dictionary(uniqueKeysWithValues: groups.map { ($0.id, $0) }) : [:]
        let touched = Set(movedOut.map { String($0.prefix(while: { $0 != "/" })) })
        var picks: [String: String] = [:]
        movedOut.subtract(back)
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
        groups = restored.sorted(by: Self.largestFirst)
        skippedGroups = []
        skippedNow = []
        freeSpace = readFreeSpace()
        phase = groups.isEmpty ? .empty : .results
        return picks
    }

    /// The copies the user chose to keep after the move, asked of core again now that Undo listed their groups as they were before it. A
    /// refusal leaves the group on its earlier keeper, unticked, and is returned in words: a kept copy never changes back unsaid.
    private func keepAgain(_ picks: [String: String]) async -> [String] {
        var unkept: [String] = []
        for (id, member) in picks {
            guard let group = group(id), group.keeper != member, group.members.contains(where: { $0.id == member }) else { continue }
            let selection = FfiDuplicatesSelection(groupId: id, keeperId: member, memberIds: group.members.map(\.id).filter { $0 != member })
            let evaluation = try? await engine.duplicatesEvaluate([selection])
            guard let index = groups.firstIndex(where: { $0.id == id }) else { continue }
            guard let figures = evaluation?.groups.first(where: { $0.groupId == id }) else {
                unkept.append(DuplicatesCopy.keepLost(name: groups[index].name))
                continue
            }
            groups[index].figures = DuplicatesFigures(keeper: member, evaluation: figures)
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
        groups = []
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
}

