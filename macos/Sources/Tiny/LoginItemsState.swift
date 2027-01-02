import Foundation
import Observation
import ServiceManagement
import TinyEngine

// The Login Items sheet's state (spec 2026-12-04-login-items-page; the board's sheet, widget-board D242 to D248): one read on opening
// and on Refresh, the signature step after the
// first paint, and one switch press at a time through the app's shared action guard and its in-flight marker. Core decides and reads
// every change back; this keeps the rows, the notice and Undo. TinySift's own item is switched here, through `LaunchAtLogin`, as
// Settings › General does (Inferred: a named exception to "every operation lives in core").
//
// Public API
//   LoginItemsEngine                       core's read, signature step and two switches; `Engine` in the app, a fake in checks
//   LoginItemsState                        the sheet's rows, phase, notice, switch presses and the move of removed apps' startup files
//   StartupFilesSwitch                     whether that move shows at all
//   LoginItemsNotice                       the sheet's one result line (pending, done with Undo, a problem, a locked press)

protocol LoginItemsEngine: Sendable {
    func loginItems(startupFiles: Bool) async throws -> FfiLoginItemsReport
    func loginItemSignatures(background: Bool) async -> [FfiLoginItemCheck]
    func loginItemTurnOff(_ id: String) async throws -> FfiLoginItemChange
    func loginItemTurnOn(_ id: String) async throws -> FfiLoginItemChange
    func loginItemsStartupPreview(_ ids: [String]) async throws -> FfiStartupFilesPreview
    func loginItemsMoveStartupFiles(_ previewId: String) async throws -> FfiStartupFilesReport
}

extension Engine: LoginItemsEngine {}

/// Whether the sheet lists the startup files of removed apps first and moves the ticked ones to the Trash (spec
/// 2027-01-01-startup-files-of-removed-apps): on in development and canary builds, where the Develop menu turns it off and on; off in a
/// release until the owner says it is on.
enum StartupFilesSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.startupFiles) }
}

/// The result line under the sheet's header (`BoardLoginItemsSheet.Result`). A new notice replaces the last.
struct LoginItemsNotice: Equatable {
    /// nil while the change still runs (the spinner).
    let tone: ActionNotice.Tone?
    let text: String
    /// The item Undo turns back on.
    var undoID: String?
    /// The notice offers `Open Login Items` (a press on a locked switch).
    var opensSettings = false
    /// The list is read again right after it, and what that read warns of does not take its place.
    var outlastsRead = false
    var id = UUID()

    var running: Bool { tone == nil }
}

@MainActor @Observable
final class LoginItemsState {
    enum Direction: Equatable, Sendable { case off, on }

    enum Phase: Equatable {
        /// Nothing read yet in this session.
        case idle
        /// A read runs; the rows of the last read stay on screen while it does.
        case reading
        case loaded
        /// The read failed with nothing read before it.
        case failed(String)
    }

    private(set) var phase = Phase.idle
    /// Core's rows of the last read, the signature step's verdicts folded in.
    private(set) var coreRows: [LoginItemRow] = []
    private(set) var readAt: Date?
    /// The items whose change runs now, and which way. A Refresh keeps them (Inferred).
    private(set) var changing: [String: Direction] = [:]
    private(set) var notice: LoginItemsNotice?
    /// The startup files ticked to move. Nothing is ever ticked for the person, and a new visit starts with none.
    private(set) var startupTicks: Set<String> = []
    /// From the press on the button to the answer in its dialog; the ticks hold still meanwhile.
    private(set) var startupAsks = false
    private(set) var movesStartupFiles = false
    /// The preview the dialog on screen speaks for.
    @ObservationIgnored private var startupPreview: FfiStartupFilesPreview?
    /// TinySift's own Open at Login item; the app delegate hands over the one Settings › General switches. Nil in checks and scenes
    /// that give none.
    var ownItem: LaunchAtLogin? {
        didSet { ownSwitchedThisSession = false }
    }
    /// Opens System Settings › General › Login Items; a check replaces it.
    @ObservationIgnored var openSystemSettings: @MainActor () -> Void = { SMAppService.openSystemSettingsLoginItems() }
    /// What the clock says, for `Read 2 minutes ago`.
    var currentDate: Date { now() }

    @ObservationIgnored private let engine: any LoginItemsEngine
    @ObservationIgnored private let actions: ActionState
    @ObservationIgnored private let now: () -> Date
    /// Keeps TinySift's own row listed after turning it off this session so its switch stays reachable as Undo.
    private var ownSwitchedThisSession = false
    /// A Refresh asked while a change ran: it reads once the change ends, since core's gate refuses a read beside a write.
    @ObservationIgnored private var rereadAfterChange = false
    /// Bumped by each read, so a slow signature step from an older read is dropped.
    @ObservationIgnored private var generation = 0
    /// The person opened the sheet or asked for a read. Until then the signature step opens nothing in a folder macOS asks about, so
    /// launching the app raises no permission question (D268); from then on it checks every item.
    @ObservationIgnored private var asked = false
    /// The step that opens the items left unchecked. It waits as long as macOS asks the person, so only one runs at a time.
    @ObservationIgnored private var opening: Task<Void, Never>?
    /// The last read's items no check has judged though one should have (`LoginItemRow.unchecked`).
    private var hasUnchecked: Bool { coreRows.contains(where: \.unchecked) }

    init(engine: any LoginItemsEngine, actions: ActionState, now: @escaping () -> Date = Date.init) {
        self.engine = engine
        self.actions = actions
        self.now = now
    }

    static let ownID = "tinysift:main-app"

    /// Every row the page draws: core's, and TinySift's own unless core lists it (`is_tinysift`).
    var rows: [LoginItemRow] {
        guard let own = ownRow, !coreRows.contains(where: { $0.isTinySift && $0.section == .openAtLogin }) else { return coreRows }
        return coreRows + [own]
    }

    var page: LoginItemsPage { LoginItemsPage(rows: rows) }

    var isReading: Bool { phase == .reading }
    var isChanging: Bool { !changing.isEmpty || movesStartupFiles }

    /// The sidebar's figure: how many items the page lists, from the last read; nothing before a read or when there are none.
    var sidebarFigure: String? {
        guard readAt != nil else { return nil }
        let total = page.total
        return total == 0 ? nil : total.formatted()
    }

    private var ownRow: LoginItemRow? {
        guard let ownItem, ownSwitchedThisSession || ownItem.isOn || ownItem.needsApproval else { return nil }
        let bundle = Bundle.main.bundlePath
        let name = (Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "TinySift"
        return LoginItemRow(id: Self.ownID, section: .openAtLogin, name: name, detail: bundle, ownerName: name, ownerKey: Self.ownID,
                            iconPath: bundle, on: ownItem.isOn, running: true, lock: ownItem.needsApproval ? .needsApproval : nil, isTinySift: true)
    }

    // MARK: Reading

    /// The board's and the app's own first read, which nobody asked for; a later call keeps the list until Refresh.
    func readIfNeeded() {
        if phase == .idle { _ = read(endingNotice: true) }
    }

    /// The sheet opened: reads if nothing has yet, and checks the items left unchecked. A read still running checks them itself.
    @discardableResult
    func sheetOpened() -> Task<Void, Never>? {
        asked = true
        if !startupAsks { startupTicks = [] }
        if phase == .idle { return read(endingNotice: true) }
        guard hasUnchecked, phase != .reading, opening == nil else { return nil }
        let read = generation
        return Task { await checkUnchecked(read) }
    }

    /// Reads everything that starts on its own again (⌘R). During a change it waits for the change to end; a read already running
    /// is not started twice. A read the person asks for ends the last result line and its Undo, as a new scan does on the board's
    /// other tool sheets (widget-board D92, D246); the switch stays the lasting way back.
    @discardableResult
    func refresh() -> Task<Void, Never>? {
        asked = true
        return read(endingNotice: true)
    }

    private func read(endingNotice: Bool) -> Task<Void, Never>? {
        guard phase != .reading else { return nil }
        if isChanging {
            rereadAfterChange = true
            return nil
        }
        // Nothing changes now, so the notice is settled; a Refresh asked during a change keeps the change's own line (`finish`), and a
        // read warning or failure does not take the place of its Undo (D246).
        if endingNotice { notice = nil }
        let keepsNotice = !endingNotice && (notice?.undoID != nil || notice?.outlastsRead == true)
        let firstRead = readAt == nil
        phase = .reading
        generation += 1
        let read = generation
        ownItem?.refresh()
        return Task {
            do {
                let report = try await engine.loginItems(startupFiles: StartupFilesSwitch.isOn)
                guard read == generation else { return }
                let deferred = Set(report.deferred)
                coreRows = report.items.map {
                    var row = LoginItemRow($0, listAvailable: report.openAtLoginAvailable)
                    row.unchecked = deferred.contains(row.id)
                    return row
                }
                readAt = now()
                phase = .loaded
                dropTicks()
                if !report.warnings.isEmpty, !keepsNotice {
                    notice = LoginItemsNotice(tone: .warning, text: LoginItemsCopy.readWarning(report.warnings))
                }
                await signatures(read)
            } catch {
                guard read == generation else { return }
                // A read refused or failed after an earlier one keeps that list and says why; with nothing read, the page says it.
                if firstRead {
                    phase = .failed(ActionCopy.describe(error))
                } else {
                    phase = .loaded
                    if !keepsNotice {
                        notice = LoginItemsNotice(tone: .warning, text: "\(LoginItemsCopy.readFailedTitle). \(ActionCopy.describe(error))")
                    }
                }
            }
        }
    }

    /// The slow step after the first paint: drops what Apple signed, marks `com.apple.*` items Apple did not sign, and names a better
    /// owner where the developer's team id found one. What may make macOS ask comes last and only once the person looks, so no other row
    /// waits for the answer.
    private func signatures(_ read: Int) async {
        fold(await engine.loginItemSignatures(background: true), read)
        if asked { await checkUnchecked(read) }
    }

    private func checkUnchecked(_ read: Int) async {
        while let running = opening { await running.value }
        guard read == generation, hasUnchecked else { return }
        let task = Task {
            fold(await engine.loginItemSignatures(background: false), read)
            opening = nil
        }
        opening = task
        await task.value
    }

    private func fold(_ checks: [FfiLoginItemCheck], _ read: Int) {
        guard read == generation, !checks.isEmpty else { return }
        let byID = Dictionary(checks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        coreRows = coreRows.compactMap { row in
            guard let check = byID[row.id] else { return row }
            if check.apple { return nil }
            var row = row
            row.apply(check)
            return row
        }
        dropTicks()
    }

    // MARK: Switching

    /// A switch press. A locked switch says why and offers System Settings; a switchable one turns the item the other way, one change
    /// at a time through the app's action guard, and the row shows what core read back.
    @discardableResult
    func toggle(_ id: String) -> Task<Void, Never>? {
        guard let row = rows.first(where: { $0.id == id }), changing[id] == nil else { return nil }
        if let lock = row.lock {
            // System Settings can act on every locked item but one TinySift cannot read.
            var opens = true
            if case .unreadable = lock { opens = false }
            notice = LoginItemsNotice(tone: .info, text: LoginItemsCopy.lockedPress(row.said, lock: lock, on: row.on), opensSettings: opens)
            return nil
        }
        let direction: Direction = row.on ? .off : .on
        let summary = LoginItemsCopy.turning(direction, row.said)
        let marker = UUID()
        guard actions.beginTracked(marker, summary: summary) else {
            notice = LoginItemsNotice(tone: .warning, text: actions.notice?.text ?? ActionCopy.busy.text)
            return nil
        }
        changing[id] = direction
        notice = LoginItemsNotice(tone: nil, text: LoginItemsCopy.pending(direction, row.said))
        // Only the synthetic SMAppService row is switched through LaunchAtLogin; any core-discovered item goes through core.
        if row.id == Self.ownID {
            switchOwn(direction, name: row.said)
            finish(id, marker: marker)
            return nil
        }
        let engine = engine
        return Task {
            defer { finish(id, marker: marker) }
            do {
                let change = direction == .off ? try await engine.loginItemTurnOff(id) : try await engine.loginItemTurnOn(id)
                apply(change)
                let said = LoginItemsCopy.outcome(change, name: row.said, direction: direction, openAtLogin: row.section == .openAtLogin)
                // Undo is the way back whenever the item ended up off, a half state included (still running): the switch stays the
                // lasting Undo (D4). A refusal changed nothing.
                let undo = direction == .off && change.outcome != .refused && !change.enabled ? id : nil
                notice = LoginItemsNotice(tone: said.tone, text: said.text, undoID: undo)
            } catch {
                notice = LoginItemsNotice(tone: .failure, text: LoginItemsCopy.failed(direction, row.said, error))
            }
        }
    }

    /// Undo on the result line: turns the item back on, through the same path as its switch.
    @discardableResult
    func undo() -> Task<Void, Never>? {
        guard let id = notice?.undoID, let row = rows.first(where: { $0.id == id }), !row.on else { return nil }
        return toggle(id)
    }

    func dismissNotice() {
        guard notice?.running != true else { return }
        notice = nil
    }

    /// `Open Login Items` on a locked press's result line, and the header's `System Settings`.
    func openLoginItems() {
        openSystemSettings()
        if notice?.opensSettings == true { notice = nil }
    }

    /// The row takes what core read back, whatever was asked: the switch matches the real state.
    private func apply(_ change: FfiLoginItemChange) {
        guard change.outcome != .refused, change.outcome != .unconfirmed,
              let index = coreRows.firstIndex(where: { $0.id == change.id }) else { return }
        coreRows[index].on = change.enabled
        coreRows[index].running = change.pid != nil
    }

    private func switchOwn(_ direction: Direction, name: String) {
        guard let ownItem else {
            notice = LoginItemsNotice(tone: .warning, text: LoginItemsCopy.ownUnavailable(name))
            return
        }
        ownItem.set(direction == .on)
        ownSwitchedThisSession = true
        let said = LoginItemsCopy.ownOutcome(ownItem.isOn, needsApproval: ownItem.needsApproval, name: name, failure: ownItem.failure)
        notice = LoginItemsNotice(tone: said.tone, text: said.text,
                                  undoID: direction == .off && !ownItem.isOn && !ownItem.needsApproval ? Self.ownID : nil,
                                  opensSettings: ownItem.needsApproval)
    }

    // MARK: Startup files of removed apps

    /// The rows TinySift may move, by name; none while the feature is off.
    var startupRows: [LoginItemRow] { StartupFilesSwitch.isOn ? page.leftBehind : [] }

    /// A tick of a row that may no longer move goes with it.
    private func dropTicks() { startupTicks.formIntersection(coreRows.filter(\.removable).map(\.id)) }

    func toggleStartupTick(_ id: String) {
        guard !startupAsks, !movesStartupFiles, startupRows.contains(where: { $0.id == id }) else { return }
        if startupTicks.remove(id) == nil { startupTicks.insert(id) }
    }

    /// What holds the button besides a missing tick, for its tooltip.
    var startupHeld: String? { isReading ? LoginItemsCopy.reading : isChanging || actions.isRunning ? UninstallCopy.busy : nil }

    var canMoveStartupFiles: Bool { !startupTicks.isEmpty && !startupAsks && startupHeld == nil }

    /// The button: core freezes the ticked files, and the dialog names exactly those. Nil when nothing may move, with the reason on the
    /// result line.
    func requestStartupMove() async -> ConfirmationCopy? {
        guard canMoveStartupFiles else { return nil }
        startupAsks = true
        let ids = startupRows.map(\.id).filter(startupTicks.contains)
        do {
            let preview = try await engine.loginItemsStartupPreview(ids)
            guard preview.files.map(\.id) == ids else { throw FfiError.PreviewInvalid(detail: "it names other files") }
            startupPreview = preview
            return LoginItemsCopy.startupConfirmation(preview.files)
        } catch {
            startupAsks = false
            notice = LoginItemsNotice(tone: .warning, text: LoginItemsCopy.startupRefused(error), outlastsRead: true)
            _ = read(endingNotice: false)
            return nil
        }
    }

    /// No window could show the dialog: nothing runs, and the result line says why.
    func startupConfirmationUnavailable() {
        endStartupQuestion()
        notice = LoginItemsNotice(tone: .warning, text: UninstallCopy.confirmationUnavailable.text)
    }

    private func endStartupQuestion() {
        startupAsks = false
        startupPreview = nil
    }

    /// The dialog's answer, taken once.
    @discardableResult
    func finishStartupConfirmation(_ confirmed: Bool) -> Task<Void, Never>? {
        guard let preview = startupPreview else { return nil }
        endStartupQuestion()
        guard confirmed else { return nil }
        let summary = LoginItemsCopy.startupSummary(preview.files), marker = UUID()
        // Turned off while the dialog was open.
        guard StartupFilesSwitch.isOn else { return nil }
        guard !isReading, !isChanging, !actions.isRunning else {
            notice = LoginItemsNotice(tone: .warning, text: UninstallCopy.busy)
            return nil
        }
        guard actions.beginTracked(marker, summary: summary, items: preview.files.map { PlannedRemoval(path: $0.path) }) else {
            notice = LoginItemsNotice(tone: .warning, text: actions.notice?.text ?? UninstallCopy.busy)
            return nil
        }
        movesStartupFiles = true
        startupTicks = []
        notice = LoginItemsNotice(tone: nil, text: LoginItemsCopy.startupMoving)
        let engine = engine
        return Task {
            var said: (tone: ActionNotice.Tone, text: String)
            do {
                let report = try await engine.loginItemsMoveStartupFiles(preview.previewId)
                said = LoginItemsCopy.startupOutcome(report)
                // Gone from the list even when the read below fails.
                let moved = Set(report.results.filter { $0.outcome == .movedToTrash }.map(\.id))
                coreRows.removeAll { moved.contains($0.id) }
            } catch let error as FfiError {
                // Another scan held core: nothing ran, so the ticks are as they were.
                if case .Busy = error { startupTicks = Set(preview.files.map(\.id)) }
                said = (.warning, LoginItemsCopy.startupRefused(error))
            } catch {
                // A Rust panic or bridge failure: files may or may not have moved. Never retried.
                said = (.unknown, UninstallCopy.unknownOutcome(summary).text)
            }
            notice = LoginItemsNotice(tone: said.tone, text: said.text, outlastsRead: true)
            actions.endTracked(marker)
            movesStartupFiles = false
            rereadAfterChange = false
            await read(endingNotice: false)?.value
        }
    }

    private func finish(_ id: String, marker: UUID) {
        actions.endTracked(marker)
        changing[id] = nil
        if rereadAfterChange, !isChanging {
            rereadAfterChange = false
            _ = read(endingNotice: false)
        }
    }
}
