import Foundation
import Observation
import TinyEngine

/// What the user is asked to confirm. Targets are copied when the dialog opens,
/// so a refresh cannot change what gets signalled.
struct ActionRequest: Identifiable, Equatable {
    enum Target: Equatable {
        case process(FfiProcessInfo, FfiTerminateKind)
        case app(AppQuitTarget)
        /// End several sessions at once (`PopoverAction.endAll`, the Idle header): each a copied process, asked to quit by its PID and
        /// start time, so one that ended or was renumbered since the dialog opened is never signalled.
        case processes([FfiProcessInfo])
        /// Quit or Force Quit every process of a `×N` fold (SP91), copied when the dialog opens: each asked by its PID and start time,
        /// so one that ended or was renumbered since is never signalled.
        case group([FfiProcessInfo], FfiTerminateKind)
        /// Quit what ended agent sessions left running (`LeftBehindQuit`): each tree's top process first, and what it started only once that one
        /// has exited.
        case leftBehind([LeftBehindTarget])
        /// Stop a background tool with its own command (`SmartCleanHeldFlow`), by core's process name.
        case tool(String)
    }
    let id = UUID()
    let target: Target
    let title: String
    let message: String
    let confirmLabel: String
    let isDestructive: Bool
    /// Stored in the in-flight marker and shown if the outcome is unknown.
    let summary: String
    /// Where the confirmation shows: the window shows its own; the popover shows the popover's (UG-PO8).
    var asker = ActionAsker.window
    /// What the question lists, one line each.
    var rows: [ConfirmationCopy.Row] = []
}

/// Who asked for a confirmation, and so who shows it.
enum ActionAsker: Equatable, Sendable {
    case window, popover
}

/// The one tracked mutation running now: a Quit, Force Quit, app Quit or cleanup.
struct RunningAction: Equatable {
    let id: UUID
    let summary: String
}

/// The notice a confirmed request ended with, so the surface that asked can show its own result and nobody else's.
struct RequestOutcome: Equatable {
    let id: UUID
    let notice: ActionNotice
}

struct ActionNotice: Equatable {
    enum Tone { case success, info, warning, failure, unknown }
    let tone: Tone
    let text: String
    /// It speaks for work done while nobody watched, so it waits for the person (`ActionToast.lingers`).
    var staysUntilDismissed = false
    /// The runs it speaks for left a list of what they were about to take: the notice offers it (`BoardSheet.interrupted`).
    var offersItems = false
}

/// User-facing copy for every action, outcome and refusal. Rust decides; Swift explains.
enum ActionCopy {
    static let busy = ActionNotice(tone: .warning,
        text: "Another operation is running. Nothing was sent; try again when it finishes.")

    /// A write asked for while another feature's scan runs: core refuses it until the scan ends, so nothing is sent
    /// (PR10). `scan` is `RunningScan.holdsUp`.
    static func waitsForScan(_ scan: String) -> String { "\(scan). Nothing was sent; try again when it finishes." }

    static let confirmationUnavailable = ActionNotice(tone: .failure,
        text: "Couldn’t show the confirmation; nothing was sent.")

    /// A Quit asked for while another confirmation waits for its answer: one question at a time, so nothing opens. A Quit notice says
    /// `Nothing was quit` where no quit request went out (owner, 2026-12-17): `sent` is the signal's word, not the person's.
    static let questionOpen = ActionNotice(tone: .warning,
        text: "Another confirmation is waiting for an answer. Nothing was quit; answer it first.")

    static func label(_ process: FfiProcessInfo) -> String { "“\(process.name)” (PID \(process.pid))" }

    static func request(_ process: FfiProcessInfo, kind: FfiTerminateKind) -> ActionRequest {
        let target = label(process)
        switch kind {
        case .graceful:
            return ActionRequest(target: .process(process, kind), title: "Quit “\(process.name)”?",
                message: "PID \(process.pid). Unsaved work in it may be lost.",
                confirmLabel: "Quit", isDestructive: false, summary: "Quit \(target)")
        case .force:
            return ActionRequest(target: .process(process, kind), title: "Force Quit “\(process.name)”?",
                message: "PID \(process.pid) stops at once and can’t save. Unsaved work in it is lost.",
                confirmLabel: "Force Quit", isDestructive: true, summary: "Force Quit \(target)")
        }
    }

    static func request(app: AppQuitTarget) -> ActionRequest {
        ActionRequest(target: .app(app), title: "Quit “\(app.name)”?",
            message: "It may ask you to save documents first.",
            confirmLabel: "Quit", isDestructive: false, summary: "Quit app “\(app.name)”")
    }

    /// Stop on a held line: the tool's own command, never a signal.
    static func request(stopping tool: String) -> ActionRequest {
        ActionRequest(target: .tool(tool), title: "Stop \(tool)?", message: "The next Rust build starts it again.",
            confirmLabel: "Stop", isDestructive: false, summary: "Stop \(tool)")
    }

    static func notice(_ stop: FfiToolStop, tool: String) -> ActionNotice {
        switch stop {
        case .stopped:
            return ActionNotice(tone: .success, text: "\(tool) stopped.")
        case .refused(state: .inUse(let builder)):
            return ActionNotice(tone: .warning, text: "\(tool) is in use by a build (\(builder)), so it was not stopped. Try again when it finishes.")
        case .refused(state: .unsupported):
            return ActionNotice(tone: .failure, text: "TinySift could not find the \(tool) command, so nothing was stopped.")
        case .refused:
            return ActionNotice(tone: .warning, text: "TinySift could not tell whether a build uses \(tool), so nothing was stopped.")
        case .stillRunning:
            return ActionNotice(tone: .warning, text: "\(tool) is still running.")
        case .failed(let detail):
            return ActionNotice(tone: .failure, text: "\(tool) could not be stopped. \(detail)")
        }
    }

    /// Uninstall… on a running app: the same Quit, saying why it is asked; the uninstall review opens once the quit ends.
    static func requestBeforeUninstall(app: AppQuitTarget) -> ActionRequest {
        ActionRequest(target: .app(app), title: "Quit “\(app.name)” to uninstall it?",
            message: "An app can’t be uninstalled while it runs. It may ask you to save documents first; the uninstall review opens once it quits.",
            confirmLabel: "Quit", isDestructive: false, summary: "Quit app “\(app.name)”")
    }

    /// Quit all or Force Quit all of a fold: names the fold, the count and the PIDs, so the dialog says what it will touch (PO5).
    static func request(group processes: [FfiProcessInfo], name: String, kind: FfiTerminateKind) -> ActionRequest {
        let shown = processes.prefix(6).map { String($0.pid) }.joined(separator: ", ")
        let pids = "PIDs \(shown)" + (processes.count > 6 ? " and \(processes.count - 6) more" : "")
        let verb = kind == .force ? "Force Quit all" : "Quit all"
        let consequence = kind == .force ? "Unsaved work in them is lost." : "macOS may start them again when it needs them."
        return ActionRequest(target: .group(processes, kind), title: "\(verb) \(processes.count) “\(name)”?",
            message: "\(pids). \(consequence)", confirmLabel: kind == .force ? "Force Quit" : "Quit", isDestructive: kind == .force,
            summary: "\(verb) \(processes.count) “\(name)”")
    }

    /// One notice for a whole fold: how many left, and how many did not, without claiming more than core said.
    static func notice(group results: [EndOutcome], name: String, kind: FfiTerminateKind) -> ActionNotice {
        let verb = kind == .force ? "Force Quit" : "Quit"
        var exited = 0, gone = 0, running = 0, failed = 0
        var unknown = false
        for result in results {
            switch result {
            case .outcome(.exited): exited += 1
            case .outcome(.alreadyExited): gone += 1
            case .outcome(.stillRunning): running += 1
            case .outcome, .failed: failed += 1
            case .unknown: unknown = true
            }
        }
        var parts = ["\(verb): \(exited) of \(results.count) “\(name)” exited."]
        if gone > 0 { parts.append("\(gone) had already exited.") }
        if running > 0 { parts.append("\(running) still running.") }
        if failed > 0 { parts.append("\(failed) could not be signalled.") }
        if unknown { parts.append("TinySift could not confirm some results; check before trying again.") }
        let tone: ActionNotice.Tone = unknown ? .unknown : failed > 0 ? .failure : running > 0 ? .warning : exited == 0 ? .info : .success
        return ActionNotice(tone: tone, text: parts.joined(separator: " "))
    }

    static func refusal(_ reason: FfiRefusal) -> String {
        switch reason {
        case .ownProcess: return "This is TinySift itself."
        case .ownParent: return "This process launched TinySift."
        case .systemProcess: return "This is a core system process (PID 0 or 1)."
        case .otherUser: return "It belongs to another user. TinySift only acts on your own processes."
        case .protected(let name): return "\(name) keeps your login session running, so TinySift protects it."
        case .identityUncertain: return "It started after the port lookup, so it may not own this port. Ports are read again \(ResourceSeries.everyInterval)."
        }
    }

    /// Rust's refusal from the last sample; `processTerminate` still re-checks it.
    static func eligibility(_ process: FfiProcessInfo) -> String? { process.refusal.map(refusal) }

    static func notice(_ outcome: FfiTerminateOutcome, process: FfiProcessInfo, kind: FfiTerminateKind) -> ActionNotice {
        let target = label(process)
        let verb = kind == .force ? "Force Quit" : "Quit"
        switch outcome {
        case .exited:
            return ActionNotice(tone: .success, text: "\(verb): \(target) exited.")
        case .stillRunning where kind == .graceful:
            return ActionNotice(tone: .warning, text: "\(target) is still running 2 seconds after Quit. It may be saving or ignoring the request. Use Force Quit… only if losing unsaved work is acceptable.")
        case .stillRunning:
            return ActionNotice(tone: .warning, text: "\(target) is still running after Force Quit. The list updates \(ResourceSeries.everyInterval).")
        case .alreadyExited:
            return ActionNotice(tone: .info, text: "\(target) had already exited. Nothing was quit.")
        case .permissionDenied:
            return ActionNotice(tone: .failure, text: "macOS denied \(verb) for \(target). TinySift does not request elevated rights.")
        case .identityChanged:
            return ActionNotice(tone: .warning, text: "PID \(process.pid) now belongs to a different process, so nothing was quit. Select the current process and try again.")
        case .refused(let reason):
            return ActionNotice(tone: .failure, text: "TinySift did not \(verb.lowercased()) \(target). \(refusal(reason))")
        }
    }

    static func notice(_ outcome: AppQuitOutcome, app: AppQuitTarget) -> ActionNotice {
        let name = "“\(app.name)”"
        switch outcome {
        case .exited:
            return ActionNotice(tone: .success, text: "\(name) quit.")
        case .stillRunning:
            return ActionNotice(tone: .warning, text: "\(name) is still open after \(AppQuit.settleSeconds) seconds. It may be showing a save dialog or declined to quit. TinySift never force quits an app automatically.")
        case .alreadyExited:
            return ActionNotice(tone: .info, text: "\(name) had already quit.")
        case .identityChanged:
            return ActionNotice(tone: .warning, text: "\(name) was relaunched or replaced, so nothing was quit. Select it again and retry.")
        case .notSent:
            return ActionNotice(tone: .failure, text: "macOS did not accept the quit request for \(name). Nothing was quit.")
        }
    }

    /// Typed adapter errors: the call failed before or instead of signalling.
    static func notice(_ error: FfiError, summary: String) -> ActionNotice {
        if case .Busy = error { return busy }
        return ActionNotice(tone: .failure, text: "\(summary) failed. \(describe(error))")
    }

    static func unknownOutcome(_ summary: String) -> ActionNotice {
        ActionNotice(tone: .unknown, text: "TinySift could not confirm the result of: \(summary). Check whether the target is still running before trying again.")
    }

    /// `listed`: those that left their list, so what is gone and what is still there can be told. The others keep their warning.
    static func interrupted(_ summaries: [String], listed: [String] = []) -> ActionNotice {
        if !listed.isEmpty {
            let warning = summaries.isEmpty ? "" : " The result of \(summaries.joined(separator: "; ")) is unknown: check the target before trying again."
            return ActionNotice(tone: .unknown,
                                text: "TinySift stopped during: \((listed + summaries).joined(separator: "; ")). It may not have finished; nothing is repeated automatically.\(warning)",
                                offersItems: true)
        }
        return ActionNotice(tone: .unknown, text: "TinySift stopped during: \(summaries.joined(separator: "; ")). Its result is unknown. Check the target before trying again; nothing is repeated automatically.")
    }

    static func markerFailed(_ summary: String, _ error: any Error) -> ActionNotice {
        if InFlightMarker.isDiskFull(error) {
            return ActionNotice(tone: .failure, text: "\(summary) was not started: the disk is full. Empty the Trash or delete one large file in Finder, then try again.")
        }
        return ActionNotice(tone: .failure, text: "\(summary) was not started: TinySift could not record it safely. \(error.localizedDescription)")
    }

    /// " after 15 minutes": the lifetime Rust gave a preview, never a fixed number; empty when unknown.
    static func lifetime(_ seconds: UInt64?) -> String {
        guard let seconds else { return "" }
        let minutes = max(1, Int((seconds + 59) / 60))
        return " after \(minutes) \(minutes == 1 ? "minute" : "minutes")"
    }

    static func describe(_ error: any Error) -> String {
        guard let error = error as? FfiError else { return error.localizedDescription }
        switch error {
        case .Busy: return busy.text
        case .Cancelled: return "The operation was cancelled."
        case .InvalidInput(let detail): return "TinySift rejected the request: \(detail)"
        case .Operation(let detail), .Io(let detail): return PermissionCopy.readRefusal(detail) ?? detail
        // A read macOS refused is a permission, never something the app does not support.
        case .Unsupported(let detail): return PermissionCopy.readRefusal(detail) ?? "Not supported: \(detail)"
        case .AutomationDenied(let detail): return "macOS denied Automation access. \(detail)"
        case .PreviewInvalid(let detail): return "The preview is no longer valid. \(detail)"
        // Smart Clean's folder scan refused a folder that holds apps' or tools' own files (FS15).
        case .NotProjectFolder: return FolderScopeCopy.toolFolder
        case .UntrustedHome(let detail): return "TinySift’s HOME folder cannot be trusted (\(detail))."
        case .ProtectionUnavailable(let detail): return "TinySift cannot read its list of kept paths. \(detail)"
        case .ProtectionChanged: return "The list of kept paths changed. Reload it and decide again."
        case .ProtectionNotSaved(let detail): return "The change to the kept paths was not saved; the earlier list is intact. \(detail)"
        case .ProtectionSaveUncertain(let detail): return "TinySift could not confirm the change to the kept paths. Reload the list before trusting it; nothing is repeated automatically. \(detail)"
        case .UninstallRefused(let refusal): return "Uninstall was refused before anything moved. \(UninstallCopy.refusal(refusal)) Review the app again."
        case .BrowserPrivacyRefused: return "The browser’s cookies were not cleaned; nothing changed."
        case .BrowserPrivacyFailed(let detail, _): return "Cleaning the browser’s cookies stopped partway. \(detail)"
        }
    }
}

/// Confirmation and execution of Quit / Force Quit. Nothing is queued: a request
/// while another action runs is rejected with the busy notice.
@MainActor @Observable
final class ActionState {
    enum Banner: Equatable {
        case running(RunningAction)
        case notice(ActionNotice)
    }
    typealias Terminate = @Sendable (FfiTerminateTarget, FfiTerminateKind) async throws -> FfiTerminateOutcome
    typealias QuitApp = @MainActor (AppQuitTarget) async -> AppQuitOutcome
    typealias StopTool = @Sendable (String) async throws -> FfiToolStop

    private(set) var pending: ActionRequest? {
        didSet { if pending == nil { pendingCheck = nil } }
    }
    @ObservationIgnored private var pendingCheck: (() -> ActionNotice?)?
    private(set) var running: RunningAction?
    /// The background tool being stopped: it holds core's write gate (`AppState.runningWrite`), as no Quit does.
    private(set) var stoppingTool: String?
    /// An unknown outcome, and a notice that waits for the person, stay until dismissed themselves: a later notice only covers them.
    private(set) var notice: ActionNotice? {
        didSet {
            guard let notice, notice.tone == .unknown || notice.staysUntilDismissed, !unresolved.contains(notice) else { return }
            unresolved.append(notice)
        }
    }
    @ObservationIgnored private var unresolved: [ActionNotice] = []
    /// The last confirmed request's own notice (`outcome(of:)`).
    private var lastOutcome: RequestOutcome?
    @ObservationIgnored var onFinish: @MainActor () -> Void = {}
    /// A tracked mutation (a clean, a move, an Undo, an uninstall, a Homebrew run) ended, whatever its result.
    @ObservationIgnored var onTrackedEnd: @MainActor () -> Void = {}
    /// A tracked mutation took the guard and starts now.
    @ObservationIgnored var onTrackedBegin: @MainActor () -> Void = {}
    /// A tool's run ended with its report, before its tracked mutation does: what it took, for the board (`AppState.boardRemoved`).
    @ObservationIgnored var onRemoved: @MainActor (BoardRemoval) -> Void = { _ in }
    @ObservationIgnored private let terminate: Terminate
    @ObservationIgnored private let quitApp: QuitApp
    @ObservationIgnored private let stopTool: StopTool
    @ObservationIgnored private let marker: InFlightMarker
    /// Markers found at launch; dismissing their own notice clears only these.
    @ObservationIgnored private var interrupted: [UUID] = []
    @ObservationIgnored private var interruptedNotice: ActionNotice?
    /// Those that left a list of what they were about to take, for `BoardSheet.interrupted`; kept in memory until the app quits.
    let interruptedRuns: [InFlightMarker.Entry]
    /// The app's own state keeps a reserve for a full disk (`keepReserve`); checks and scenes write none.
    @ObservationIgnored private var keepsReserve = false

    init(terminate: @escaping Terminate, quitApp: @escaping QuitApp, stopTool: @escaping StopTool = { _ in .refused(state: .unsupported) },
         marker: InFlightMarker) {
        self.terminate = terminate
        self.quitApp = quitApp
        self.stopTool = stopTool
        self.marker = marker
        let leftover = marker.pending
        interruptedRuns = leftover.filter { !$0.items.isEmpty }
        if !leftover.isEmpty {
            interrupted = leftover.map(\.id)
            let launchNotice = ActionCopy.interrupted(leftover.filter(\.items.isEmpty).map(\.summary), listed: interruptedRuns.map(\.summary))
            interruptedNotice = launchNotice
            notice = launchNotice
            unresolved = [launchNotice]
        }
    }

    var isRunning: Bool { running != nil }

    /// Keeps room aside for the marker, the list and the moves of an action started on a full disk, from launch and after each run.
    func keepReserve() {
        keepsReserve = true
        let marker = marker
        Task.detached(priority: .utility) { marker.keepReserve() }
    }

    /// Progress takes the banner slot temporarily; an earlier notice is never cleared just to show it.
    var banner: Banner? {
        if let running { return .running(running) }
        return notice.map(Banner.notice)
    }

    func request(_ process: FfiProcessInfo, kind: FfiTerminateKind) {
        open(ActionCopy.request(process, kind: kind))
    }

    func request(app: AppQuitTarget) { open(ActionCopy.request(app: app)) }

    /// A request built elsewhere (`AgentsEnd`): confirmed like any other, one at a time.
    func request(_ request: ActionRequest, recheck: (() -> ActionNotice?)? = nil) {
        open(request, recheck: recheck)
    }

    func cancel() { pending = nil }

    /// The confirmation sheet could not be shown, so the request is dropped visibly.
    func confirmationUnavailable() {
        pending = nil
        notice = ActionCopy.confirmationUnavailable
    }

    func dismissNotice() {
        if let shown = notice {
            unresolved.removeAll { $0 == shown }
            if shown == interruptedNotice {
                interrupted.forEach(marker.clear)
                interrupted = []
                interruptedNotice = nil
            }
        }
        notice = unresolved.last
    }

    /// Only the request currently shown can run, once. App Quit and process
    /// actions share `running`. The marker is durable before the call starts, so
    /// a crash mid-call is detected at next launch; without it nothing is sent.
    @discardableResult
    func confirm(_ request: ActionRequest) -> Task<Void, Never>? {
        guard pending?.id == request.id else { return nil }
        let refusal = pendingCheck?()
        pending = nil
        if let refusal { end(request.id, with: refusal); return nil }
        guard running == nil else { end(request.id, with: ActionCopy.busy); return nil }
        do { try marker.begin(request.id, summary: request.summary) } catch {
            end(request.id, with: ActionCopy.markerFailed(request.summary, error))
            return nil
        }
        running = RunningAction(id: request.id, summary: request.summary)
        return Task { await perform(request) }
    }

    /// Claims the shared guard for a mutation owned elsewhere (cleanup), with the
    /// same durable marker. Returns false, with a notice, when it must not start. `items`: what it is about to take, kept beside
    /// the marker so that a run cut short can still be told apart, item by item, at the next launch.
    func beginTracked(_ id: UUID, summary: String, items: [PlannedRemoval] = []) -> Bool {
        guard running == nil else { notice = ActionCopy.busy; return false }
        do { try marker.begin(id, summary: summary, items: items) } catch {
            notice = ActionCopy.markerFailed(summary, error)
            return false
        }
        running = RunningAction(id: id, summary: summary)
        onTrackedBegin()
        return true
    }

    /// Releases a guard taken by `beginTracked`, on any return.
    func endTracked(_ id: UUID) {
        guard running?.id == id else { return }
        marker.clear(id)
        running = nil
        if keepsReserve { keepReserve() }
        onTrackedEnd()
    }

    func post(_ notice: ActionNotice) { self.notice = notice }

    /// What `request` ended with, only while that notice is the one shown: dismissed, or covered by another, it is gone.
    func outcome(of request: UUID) -> ActionNotice? {
        guard let lastOutcome, lastOutcome.id == request, notice == lastOutcome.notice else { return nil }
        return lastOutcome.notice
    }

    /// Why a new question cannot open now: an action runs, or another question waits for its answer. `nil` when one can.
    var blocker: ActionNotice? {
        if running != nil { return ActionCopy.busy }
        return pending == nil ? nil : ActionCopy.questionOpen
    }

    /// One question at a time: a request while another waits is refused visibly, never put in its place, so the question on
    /// screen still answers for what it names.
    private func open(_ request: ActionRequest, recheck: (() -> ActionNotice?)? = nil) {
        if let blocker { notice = blocker; return }
        pendingCheck = recheck
        pending = request
    }

    /// The notice a request ended with, recorded as that request's.
    private func end(_ request: UUID, with result: ActionNotice) {
        notice = result
        lastOutcome = RequestOutcome(id: request, notice: result)
    }

    private func perform(_ request: ActionRequest) async {
        defer {
            marker.clear(request.id)
            running = nil
            if keepsReserve { keepReserve() }
            onFinish()
        }
        let result: ActionNotice
        switch request.target {
        case let .process(process, kind):
            do {
                result = ActionCopy.notice(try await terminate(FfiTerminateTarget(process), kind), process: process, kind: kind)
            } catch let error as FfiError {
                result = ActionCopy.notice(error, summary: request.summary)
            } catch {
                // A Rust panic or bridge failure: the signal may or may not have been sent.
                result = ActionCopy.unknownOutcome(request.summary)
            }
        case let .app(app):
            result = ActionCopy.notice(await quitApp(app), app: app)
        case let .processes(processes):
            result = await endAll(processes)
        case let .leftBehind(targets):
            result = await quit(left: targets)
        case let .tool(tool):
            stoppingTool = tool
            defer { stoppingTool = nil }
            do {
                result = ActionCopy.notice(try await stopTool(tool), tool: tool)
            } catch let error as FfiError {
                result = ActionCopy.notice(error, summary: request.summary)
            } catch {
                result = ActionCopy.unknownOutcome(request.summary)
            }
        case let .group(processes, kind):
            result = ActionCopy.notice(group: await signal(processes, kind), name: processes.first?.name ?? "", kind: kind)
        }
        end(request.id, with: result)
    }

    /// Asks every copied process to quit, once each, one after another: a core that gates signals refuses an overlapping one as
    /// `Busy`. One that fails, ended or changed identity never stops or redirects the others: core re-checks each PID and start
    /// time, so the result is one outcome per process.
    private func endAll(_ processes: [FfiProcessInfo]) async -> ActionNotice {
        ActionCopy.endAllNotice(await signal(processes, .graceful))
    }

    /// A dev server closes its own workers, so the top process is asked first and what outlives it after. One that is still running may be
    /// saving, so nothing below it, at any depth, is touched.
    private func quit(left targets: [LeftBehindTarget]) async -> ActionNotice {
        var results: [(name: String, outcome: LeftBehindQuit.Outcome)] = []
        for target in targets {
            var outcomes: [EndOutcome] = [], stays = Set<UInt32>()
            for process in target.processes {
                // Parents come first, so a process below one that stays is known by then.
                if process.parentPid.map(stays.contains) ?? false { stays.insert(process.pid); continue }
                let outcome = await signal([process], .graceful)
                outcomes += outcome
                switch LeftBehindQuit.outcome(outcome) {
                case .quit, .gone: break
                case .running, .failed, .unknown: stays.insert(process.pid)
                }
            }
            results.append((target.name, LeftBehindQuit.outcome(outcomes)))
        }
        return LeftBehindQuit.notice(results)
    }

    /// One outcome per process, in order, each asked once.
    private func signal(_ processes: [FfiProcessInfo], _ kind: FfiTerminateKind) async -> [EndOutcome] {
        var results: [EndOutcome] = []
        for process in processes {
            do { results.append(.outcome(try await terminate(FfiTerminateTarget(process), kind))) } catch let error as FfiError {
                results.append(.failed(error))
            } catch { results.append(.unknown) }
        }
        return results
    }
}
