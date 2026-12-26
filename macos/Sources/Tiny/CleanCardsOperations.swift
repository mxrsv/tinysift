import AppKit
import Foundation
import TinyEngine

/// What the integrator hangs on a Headroom screen without the screen knowing the Review sheet or the Done view.
struct CleanRowsHooks {
    /// Review pressed on a row (`rowID` is the card id), or the round button's Review on a screen with nothing in its scope: the
    /// screen's largest row (CR5).
    var review: @MainActor (_ screen: CleanCatalog.Screen, _ rowID: String?) -> Void = { _, _ in }
    /// The person confirmed and the run started.
    var cleanConfirmed: @MainActor (CleanConfirmed) -> Void = { _ in }
    /// A confirmed Clean whose run never started (`CleanState` refused it: the preview expired, another write holds
    /// the engine) puts the person's ticks back, as a cancel does. Smart Clean's new page only (`SmartCleanRefreshConfirmation.hooks`);
    /// every other Clean keeps what it staged, as before.
    var restoresTicksWithoutRun = false
    /// A Clean was asked for but no confirmation appeared (the preview failed or something held the engine): nothing was staged.
    var noConfirmation: @MainActor () -> Void = {}
    /// Empty Trash's own scan of the Trash row ended without reading it: nothing asks.
    var trashNotRead: @MainActor () -> Void = {}
    /// Empty Trash's own scan ended, whatever it read.
    var trashScanned: @MainActor () -> Void = {}
}

/// A confirmed Clean: which control, what it was to remove, and the run to wait on (nil when the run could not start).
struct CleanConfirmed {
    let screen: CleanCatalog.Screen
    /// The row's card id; nil for the round button.
    let rowID: String?
    let scope: CleanControlScope
    let run: Task<Void, Never>?
}

/// One press of Clean, from the press until its confirmation is up or cannot come. Whoever drew the control keeps it, to drop the press
/// when that control goes while the preview is still being built (`AppState.boardCleanAsk`). Once the confirmation is on screen the
/// question is the person's to answer, and a confirmed run is out of its reach: `drop()` then does nothing.
@MainActor final class CleanAsk {
    private enum Stage { case waiting, dropped, ended }
    private var stage = Stage.waiting
    private var putBack: (@MainActor () -> Void)?

    var isWaiting: Bool { stage == .waiting }
    var isDropped: Bool { stage == .dropped }

    /// Drops the press: no confirmation, no word, and what it staged goes back.
    func drop() {
        guard isWaiting else { return }
        stage = .dropped
        let putBack = putBack
        self.putBack = nil
        putBack?()
    }

    /// What a drop puts back, once the press has staged something.
    func onDrop(_ putBack: @escaping @MainActor () -> Void) { if isWaiting { self.putBack = putBack } }

    /// The confirmation is up, or none is coming.
    func end() {
        guard isWaiting else { return }
        stage = .ended
        putBack = nil
    }
}

/// What a Headroom screen does when someone acts on it: scan, stop, reveal, ask for access and clean (
/// NV2, SN1–SN6, CS2–CS5). Every scan goes through the scoped calls of `CleanState` (so the union rule and the queue apply) and every
/// Clean through its one preview, confirmation and run path, so the held IDs, the consent rules and the in-flight marker are the old
/// Clean screen's own.
///
/// A Clean runs the control's scope, not the ticks (CS2): it stages the scope's items in the selection for the preview, and puts the
/// user's ticks back when the confirmation is cancelled, so the Review sheet's ticks stay as the user left them.
@MainActor struct CleanCardsOperations {
    let clean: CleanState
    let navigation: CleanCardsNavigation
    let screen: CleanCatalog.Screen
    var permissions: PermissionsState?
    var xcode: XcodePresence = .system
    var hooks = CleanRowsHooks()
    /// False for Smart Clean, which has no scope of its own: after a Clean the preview's scope is cleared, not set back to `screen`'s.
    var screenScoped = true
    /// Puts the confirmation in front of the person and calls `decide` once with the answer; the default is the app's own dialog over
    /// the window. Checks replace it.
    var showConfirmation: (@MainActor (CleanState, ConfirmationCopy, String, @escaping @MainActor (Bool) -> Void) -> Void) = { clean, copy, previewId, decide in
        ConfirmDialog.confirmMove(copy, ticked: { if let tick = copy.tick { clean.deleteForGood(tick.ids, previewId: previewId) } }, unavailable: { clean.confirmationUnavailable(previewId); decide(false) }, finish: decide)
    }

    /// When the clean whose result offers Empty Trash began: its confirmation says what was in the Trash before. Nil elsewhere.
    var cleanStartedAt: Date?

    /// Whether the confirmation's `Also delete … for good` starts ticked; nil, as everywhere but Smart Clean, offers none.
    var deletingForGood: Bool?

    /// The press this asks for: an integrator that can drop it (the board's sheets) passes its own.
    var ask = CleanAsk()

    var screenScope: Set<String> { Set((CleanCatalog.cards[screen] ?? []).flatMap(\.categoryIDs)) }

    private func adapter(busy: Bool = false) -> CleanCardsAdapter {
        CleanCardsAdapter(clean: clean, screen: screen, xcode: xcode, busyElsewhere: busy)
    }

    // MARK: Scope

    /// Points the preview at this screen: report-only categories cannot be ticked while a scope is set (SC3), and a tick elsewhere
    /// is never previewed. Called when the screen appears.
    func syncScope() { clean.setScope(screenScope) }

    /// Gives the scope back when this screen goes away, but only if it is still one of this screen's: SwiftUI may run the incoming
    /// screen's `onAppear` before this one's `onDisappear`, and the incoming screen's scope must survive.
    func releaseScope() { clean.releaseScope(of: screen) }

    // MARK: Scans

    /// Remembers the order the rows are shown in, so they hold still while the scan runs (CR2).
    private func scanning(basis: CleanHeadroomBasis? = nil, _ start: () -> Task<Void, Never>?) -> Task<Void, Never>? {
        if !clean.isBusy {
            let content = adapter().content(basis: basis ?? clean.headroomBasis, disk: nil)
            navigation.rememberOrder(CleanRowModel.ordered(content.rows, scanning: false).map(\.id), of: screen)
        }
        return start()
    }

    @discardableResult
    func scanAll() -> Task<Void, Never>? { scanning { clean.scanAll(screen: screen) } }

    @discardableResult
    func scan(row id: String) -> Task<Void, Never>? {
        guard let card = adapter().cards.first(where: { $0.id == id }) else { return nil }
        return scan(categories: card.categoryIDs)
    }

    @discardableResult
    func scan(categories ids: [String]) -> Task<Void, Never>? { scanning { clean.scan(screen: screen, requesting: ids) } }

    func stop() { clean.cancel() }

    // MARK: Finder, permissions, Review

    /// Shows the path in Finder; the note says why nothing opened. Reveal can never reach cleanup.
    func reveal(_ path: String) -> String? {
        guard (try? FileManager.default.attributesOfItem(atPath: path)) != nil else { return CleanCopy.revealMissing }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        return nil
    }

    /// The app's own Full Disk Access guide for what was refused (CR4).
    func allowAccess(row id: String) {
        let ids = adapter().deniedCategories(of: id)
        guard !ids.isEmpty else { return }
        permissions?.showGuide(.fullDiskAccess)
    }

    func review(row id: String?) { hooks.review(screen, id) }

    // MARK: Clean

    func requestClean(row id: String, busy: Bool) {
        guard let scope = adapter(busy: busy).rowControl(id) else { return }
        requestClean(scope, rowID: id, busy: busy)
    }

    func requestRoundClean(busy: Bool) { requestClean(adapter(busy: busy).roundControl(), rowID: nil, busy: busy) }

    /// Why a Clean of `scope` would not start now, in the words a disabled control shows; nil when it can. `requestClean` refuses on
    /// exactly these, so a page that disables its button on them never has a press that does nothing.
    func blocker(_ scope: CleanControlScope, busy: Bool) -> String? {
        if let held = Self.writeBlocker(clean: clean, busy: busy) { return held }
        // A preview in flight or a confirmation open is a Clean already under way: a second press is ignored, not allowed to cancel it.
        if clean.previewLoading || clean.pendingConfirmation != nil || clean.phase == .executing || clean.protection.isWriting {
            return CleanCopy.waitForClean
        }
        if clean.phase == .scanning { return CleanCopy.waitForScan }
        if clean.phase != .ready || scope.isEmpty { return CleanCopy.scanFirst }
        return nil
    }

    /// What holds any write up, a Clean's or another feature's: another action holds the app's guard (`busy`), or another feature's
    /// scan holds core's gate (core would refuse the run, parallel-scans spec PR10).
    static func writeBlocker(clean: CleanState, busy: Bool) -> String? {
        if busy { return CleanCopy.waitForAction }
        return clean.scanElsewhere().map { "\($0). \(CleanCopy.waitForIt)" }
    }

    /// A fresh preview of exactly `scope`, then one confirmation that names it (CS4), then the run.
    func requestClean(_ scope: CleanControlScope, rowID: String?, busy: Bool) {
        guard !ask.isDropped else { return }
        guard blocker(scope, busy: busy) == nil else { ask.end(); return }
        let before = clean.selection
        stage(scope)
        let staged = clean.selection
        let answered = Answered()
        let decide: @MainActor (Bool) -> Void = { confirmed in
            guard !answered.value else { return }
            answered.value = true
            // A scan that started elsewhere while the dialog was open holds the run up: `finishConfirmation` says so and sends
            // nothing, and the ticks go back as for a cancel.
            let held = clean.scanElsewhere() != nil
            let run = clean.finishConfirmation(confirmed, previewId: answered.previewID ?? "")
            // A confirmed Clean that started no run (a scan elsewhere, the rules being read or saved, the guard held): told first,
            // while Clean's error still says why, since putting the ticks back clears it. An error that asks for a rescan stays on
            // its own and needs no toast.
            if confirmed, run == nil, let error = clean.error, !error.needsRescan {
                clean.actions.post(ActionNotice(tone: .warning, text: error.message))
            }
            if confirmed, !held {
                hooks.cleanConfirmed(CleanConfirmed(screen: screen, rowID: rowID, scope: scope, run: run))
                if run == nil, hooks.restoresTicksWithoutRun {
                    restore(before, staged: staged, in: scope)
                } else {
                    Task { await run?.value; settleScope(of: scope) }
                }
            } else {
                restore(before, staged: staged, in: scope)
            }
        }
        // The control went while the preview was being built (its sheet closed): the preview is dropped with the press, as the Review
        // panel's own closing drops one, and the ticks go back. No hook hears of it: the person left, so nothing is said or reopened.
        ask.onDrop {
            answered.value = true
            clean.closeReview()
            restore(before, staged: staged, in: scope)
        }
        let preview = clean.confirmPreview(for: ask) { copy, previewId in
            answered.previewID = previewId
            // Core may leave an item out or count shared blocks: the headline says what this preview takes, as its sentences do.
            let taken = clean.preview.map { scope.taking(items: $0.items.count, split: clean.selectionSplit) } ?? scope
            let base = CleanCardsConfirmation.copy(copy, scope: taken)
            // Core may have left the Trash row out of this preview: then nothing is said of it.
            let named = EmptyTrashSwitch.namesTrash && clean.previewEmptiesTrash
                ? EmptyTrashConfirmation.copy(base, scope: taken, categories: clean.categories, cleanStartedAt: cleanStartedAt,
                                              endsUndo: clean.trashHoldsUndo()) : base
            let trash = clean.categories.filter { $0.desktopAction == .emptyTrash }.flatMap(\.candidates)
                .filter { scope.candidateIDs.contains($0.id) }
            guard !trash.isEmpty, let worktrees = clean.trashedWorktrees else {
                ask.end()
                var offered = named
                offered.tick = deletingForGood.flatMap { DeleteForGood.tick(clean: clean, scope: scope, startsOn: $0) }
                showConfirmation(clean, offered, previewId, decide)
                return
            }
            // Emptying the Trash takes the worktrees moved into it for good, so the dialog names them.
            Task {
                let found = await worktrees()
                // The control went meanwhile: the drop put the ticks back.
                guard !ask.isDropped else { return }
                ask.end()
                // A tick changed or a scan started meanwhile: the preview is gone, and a dialog could only confirm nothing.
                guard clean.pendingConfirmation == previewId else {
                    decide(false)
                    hooks.noConfirmation()
                    return
                }
                let bytes = trash.reduce(UInt64(0)) { $0.saturatingAdd($1.sizeBytes) }
                showConfirmation(clean, CleanHistory.naming(found, in: named, trashBytes: bytes, now: Date()), previewId, decide)
            }
        }
        // No confirmation appeared (the preview failed, or something else holds the engine): nothing was staged for good.
        Task {
            await preview?.value
            if answered.previewID == nil, !ask.isDropped {
                ask.end()
                // Told first, while Clean's error still says why: putting the ticks back clears it.
                hooks.noConfirmation()
                restore(before, staged: staged, in: scope)
                answered.value = true
            }
        }
    }

    /// FG3: Empty Trash after a run. The Trash row is scanned again first (what the run just moved is not in the old scan), then the
    /// row's own Clean takes it through the same preview and the red confirmation (it cannot be undone). Nothing in the Trash: nothing asks.
    /// The scan is a step of this action, not a rescan: the run's report stays, so a Cancel or an empty Trash leaves
    /// Done as it was.
    func emptyTrash() {
        Task {
            let scan = clean.scan(screen: .filesTrash, requesting: [Self.trashID], keepingFeedback: true)
            let step = scan == nil ? nil : clean.stepScan
            await scan?.value
            hooks.trashScanned()
            // The sheet it was pressed on went while the row was scanned: nothing asks and nothing is said.
            guard !ask.isDropped else { return }
            let removal = clean.headroomBasis.ownClean(in: [Self.trashID])
            let readEmpty = EmptyTrashSwitch.namesTrash && TrashHoldings.readEmpty(clean.categories)
            guard !removal.isEmpty, !readEmpty else {
                ask.end()
                // Nothing to take: the press is answered, not swallowed, and only from this scan's own outcome (`lastScanRead`; `error`
                // may already be gone, cleared by a scan that waited behind this one). A scan that could not start waits its turn, and
                // one that failed has its own line.
                guard let step, clean.lastScanRead == step else { hooks.trashNotRead(); return }
                switch readEmpty ? .nothingFound : clean.reading(of: Self.trashID) {
                case .nothingFound:
                    // Read, and nothing in it (emptied in Finder since the run).
                    clean.trashFoundEmptyAfter = clean.reportRun
                    if EmptyTrashSwitch.namesTrash { clean.trashFoundEmpty() }
                    clean.actions.post(ActionNotice(tone: .info, text: CleanCopy.trashAlreadyEmpty))
                case .scanning, .notScanned:
                    break
                case .results, .reportOnly, .noPermission, .skipped, .unavailable, .failed:
                    // Not empty, or not readable: nothing here can empty it (its items are kept, private-looking or in use, or macOS
                    // refused the read). Never said to be empty.
                    clean.actions.post(ActionNotice(tone: .warning, text: CleanCopy.trashNotEmptiedHere))
                }
                return
            }
            requestClean(CleanControlScope(name: "the Trash", removal: removal), rowID: Self.trashID, busy: clean.actions.isRunning)
        }
    }

    static let trashID = "trash"

    /// Ticks exactly the scope's items, so the one preview and the one run speak for that scope and for nothing else (CS2).
    private func stage(_ scope: CleanControlScope) {
        clean.setScope(scope.categoryIDs)
        align(scope, to: scope.candidateIDs)
    }

    /// Puts back the ticks from before the press, but only where they are still as `stage` left them (`staged`). A tick that changed
    /// since (the person's, a Kept rule's) stays as it is: something other than a tick can drop the preview while it loads, which opens
    /// the locked ticks before this runs (release 0.17 B11). A tick `stage` cleared and nothing changed since is put back, even after the
    /// idle days cleared the rest; Clean then waits for a rescan, which drops stale ticks.
    private func restore(_ before: Set<String>, staged: Set<String>, in scope: CleanControlScope) {
        let current = clean.selection
        let changed = current.symmetricDifference(staged)
        align(scope, to: before.subtracting(changed).union(current.intersection(changed)))
        settleScope(of: scope)
    }

    /// Back to the screen's own scope, unless the person already left: the next screen's scope must survive.
    private func settleScope(of scope: CleanControlScope) {
        if clean.cleanScope == scope.categoryIDs { if screenScoped { syncScope() } else { clean.setScope(nil) } }
    }

    /// Makes the ticks inside the scope's categories match `wanted`, in one change; the rest of the selection stays as it is.
    private func align(_ scope: CleanControlScope, to wanted: Set<String>) {
        clean.setTicks(in: scope.categoryIDs, to: wanted)
    }
}

/// One answer per confirmation, whichever comes first: the dialog's, or the screen finding no confirmation was ever shown.
private final class Answered {
    var value = false
    var previewID: String?
}
