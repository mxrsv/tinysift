import Foundation

public struct ProcessIdentity: Hashable, Sendable {
    public let pid: UInt32
    public let startTime: UInt64

    public init(pid: UInt32, startTime: UInt64) {
        self.pid = pid
        self.startTime = startTime
    }
}

extension FfiProcessInfo {
    public var identity: ProcessIdentity { ProcessIdentity(pid: pid, startTime: startTime) }
}

public enum EngineError: LocalizedError {
    case identityChanged
    public var errorDescription: String? { "This process exited or its PID was reused. Select a current process." }
}

/// Serial actor keeps blocking FFI calls off the main actor. Blocking Rust FFI
/// calls run on dedicated GCD queues so they never pin the bounded Swift
/// Concurrency cooperative thread pool.
public actor Engine {
    /// One session per app: its operation gate must see every mutation.
    private let session = TinySession()
    /// Dedicated GCD queues keeping blocking UniFFI calls off Swift's cooperative pool.
    private static let telemetryQueue = DispatchQueue(
        label: "app.tinysift.engine.telemetry",
        qos: .userInitiated,
        attributes: .concurrent
    )
    private static let processListQueue = DispatchQueue(
        label: "app.tinysift.engine.process-list",
        qos: .userInitiated
    )
    private static let ioQueue = DispatchQueue(
        label: "app.tinysift.engine.io",
        qos: .utility,
        attributes: .concurrent
    )
    /// Protected exclusively by `processListQueue`.
    private final class SampleClock: @unchecked Sendable {
        var nextAllowed: TimeInterval = 0
    }
    private let sampleClock = SampleClock()
    private static let minimumSampleInterval: TimeInterval = 0.25

    public init() {}

    private nonisolated static func onQueue<T: Sendable>(
        _ queue: DispatchQueue,
        _ work: @escaping @Sendable () -> T
    ) async -> T {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: work()) }
        }
    }

    private nonisolated static func onQueueThrowing<T: Sendable>(
        _ queue: DispatchQueue,
        _ work: @escaping @Sendable () throws -> T
    ) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do { continuation.resume(returning: try work()) }
                catch { continuation.resume(throwing: error) }
            }
        }
    }

    /// Runs `work` on the serial `processListQueue`, spacing calls by at least
    /// `minimumSampleInterval` via `asyncAfter` without blocking a cooperative thread.
    /// Reserves each caller's slot upfront on `processListQueue` so overlapping calls
    /// never schedule back-to-back at the same deadline.
    private nonisolated func spacedProcessCall<T: Sendable>(
        _ work: @escaping @Sendable (TinySession) throws -> T
    ) async throws -> T {
        try Task.checkCancellation()
        let session = self.session
        let clock = self.sampleClock
        return try await withCheckedThrowingContinuation { continuation in
            Self.processListQueue.async {
                let now = ProcessInfo.processInfo.systemUptime
                let earliest = max(now, clock.nextAllowed)
                let remaining = earliest - now
                clock.nextAllowed = earliest + Self.minimumSampleInterval
                let run: @Sendable () -> Void = {
                    defer {
                        clock.nextAllowed = max(
                            clock.nextAllowed,
                            ProcessInfo.processInfo.systemUptime + Self.minimumSampleInterval
                        )
                    }
                    do { continuation.resume(returning: try work(session)) }
                    catch { continuation.resume(throwing: error) }
                }
                if remaining > 0 {
                    Self.processListQueue.asyncAfter(deadline: .now() + remaining, execute: run)
                } else {
                    run()
                }
            }
        }
    }

    public func list() async throws -> FfiProcessSnapshot {
        try await spacedProcessCall { try $0.processList() }
    }

    public func detail(_ identity: ProcessIdentity) async throws -> FfiProcessDetail {
        try await spacedProcessCall { session in
            let result = try session.processDetail(pid: identity.pid)
            guard result.process.identity == identity else { throw EngineError.identityChanged }
            // lsof runs after the first snapshot. Revalidate with an O(1) libproc
            // identity check instead of re-walking the whole process table.
            guard session.processIdentityAlive(pid: identity.pid, startTime: identity.startTime) else {
                throw EngineError.identityChanged
            }
            return result
        }
    }

    /// Read-only `lsof` probe followed by a PID-scoped lookup on its own core reader,
    /// so it never contends with or resets the full process sampler's CPU intervals.
    public nonisolated func listeners() async throws -> FfiListeners {
        let session = self.session
        return try await Self.onQueueThrowing(Self.telemetryQueue) { try session.processListeners() }
    }

    /// Whole-machine usage without a process walk, for the menu bar's background record. Off this actor so it never
    /// waits for a process sample; core keeps this reader apart from the process sampler's CPU intervals. CPU reads
    /// warming up on the first call.
    public nonisolated func machineUsage() async -> FfiSystemUsage {
        let session = self.session
        return await Self.onQueue(Self.telemetryQueue) { session.machineUsage() }
    }

    /// Only these processes, for the open detail panel's reads between full ones (SP96). Core measures a PID's CPU from its third
    /// consecutive read, so the first two come back unmeasured. Off this actor: core keeps these CPU intervals apart from the full
    /// read's.
    public nonisolated func listFor(_ pids: [UInt32]) async -> [FfiProcessInfo] {
        let session = self.session
        return await Self.onQueue(Self.telemetryQueue) { session.processListFor(pids: pids) }
    }

    /// Working directories of the given processes, for naming agent sessions. Read-only and ungated, one syscall per PID.
    public nonisolated func workingDirectories(_ pids: [UInt32]) async -> [UInt32: String] {
        let session = self.session
        return await Self.onQueue(Self.telemetryQueue) {
            Dictionary(session.processWorkingDirectories(pids: pids).compactMap { entry in entry.path.map { (entry.pid, $0) } },
                       uniquingKeysWith: { first, _ in first })
        }
    }

    /// The same for exact processes: a PID reused since it was listed has no entry, so a folder never names another process.
    public nonisolated func workingDirectories(of identities: [ProcessIdentity]) async -> [UInt32: String] {
        let folders = await workingDirectories(identities.map(\.pid))
        let session = self.session
        return await Self.onQueue(Self.telemetryQueue) {
            let alive = identities.filter { session.processIdentityAlive(pid: $0.pid, startTime: $0.startTime) }.map(\.pid)
            return folders.filter { alive.contains($0.key) }
        }
    }

    /// Signals one confirmed process. Runs off both the main actor and this actor:
    /// the up to two-second settle must not stall sampling. Core takes no session
    /// gate for a signal, so a running scan never refuses it.
    public nonisolated func terminate(_ target: FfiTerminateTarget,
                                      kind: FfiTerminateKind) async throws -> FfiTerminateOutcome {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) { try session.processTerminate(target: target, kind: kind) }
    }

    /// Read-only cleanup scan. Off this actor so process sampling continues;
    /// it takes the session gate, so an overlapping mutation gets `busy`.
    public nonisolated func cleanDiscover(_ options: FfiCleanOptions, token: CancellationToken,
                                          progress: any ProgressListener) async throws -> FfiDiscovery {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) {
            try session.cleanDiscover(options: options, token: token, progress: progress)
        }
    }

    /// Smart Clean's scan of one folder of the home (FS1, FS2): only the build-output categories,
    /// walked from `root`. Core checks the folder first and keeps the result apart from the whole home's (FS10), so both stay previewable;
    /// `cleanPreview` and `cleanRemove` find the scan by its IDs.
    public nonisolated func cleanDiscoverIn(_ root: String, options: FfiCleanOptions, token: CancellationToken,
                                            progress: any ProgressListener) async throws -> FfiDiscovery {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) {
            try session.cleanDiscoverIn(root: root, options: options, token: token, progress: progress)
        }
    }

    /// A page's own scan of its Clean categories (independent page scans, IS1): Projects or Browsers keeps a result apart from Smart
    /// Clean's and holds a scan slot of its own, so it runs beside Smart Clean's scan. `cleanPreview` and `cleanRemove` find it by its IDs.
    public nonisolated func cleanDiscoverPage(_ page: FfiCleanPage, options: FfiCleanOptions, token: CancellationToken,
                                              progress: any ProgressListener) async throws -> FfiDiscovery {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) {
            try session.cleanDiscoverPage(page: page, options: options, token: token, progress: progress)
        }
    }

    /// `cleanProtection` about `page`'s own scan's candidates. Read-only and ungated.
    public nonisolated func cleanPageProtection(_ page: FfiCleanPage) async throws -> FfiProtection {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) { try session.cleanPageProtection(page: page) }
    }

    /// `cleanUnkeep`, answering about `page`'s own scan's candidates. Takes the gate.
    public nonisolated func cleanPageUnkeep(_ page: FfiCleanPage, ruleId: String,
                                            expectedRevision: UInt64) async throws -> FfiProtection {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) {
            try session.cleanPageUnkeep(page: page, ruleId: ruleId, expectedRevision: expectedRevision)
        }
    }

    /// The Projects page's reading (spec 2026-12-04-projects-page): the build output of that page's own last scan grouped by project,
    /// each with its last-touched date and sleeping flag. Read-only; call it after the page's scan (`cleanDiscoverPage(.projects, ...)`).
    public nonisolated func cleanProjects(token: CancellationToken) async throws -> [FfiProject] {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) { try session.cleanProjects(token: token) }
    }

    /// `cleanProtection` about the folder scan's candidates. Read-only and ungated.
    public nonisolated func cleanFolderProtection() async throws -> FfiProtection {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) { try session.cleanFolderProtection() }
    }

    /// `cleanUnkeep`, answering about the folder scan's candidates. Takes the gate.
    public nonisolated func cleanFolderUnkeep(_ ruleId: String,
                                              expectedRevision: UInt64) async throws -> FfiProtection {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) {
            try session.cleanFolderUnkeep(ruleId: ruleId, expectedRevision: expectedRevision)
        }
    }

    /// Forgets the folder scan and its preview; the whole home's results stay. Ungated, scans nothing.
    public nonisolated func cleanDiscardFolder() async {
        let session = self.session
        await Self.onQueue(Self.ioQueue) { session.cleanDiscardFolder() }
    }

    /// The categories a scan with these options checks, without scanning. Read-only and ungated.
    public nonisolated func cleanPlaces(_ options: FfiCleanOptions) async throws -> [FfiCleanPlace] {
        let session = self.session
        return await Self.onQueue(Self.ioQueue) { session.cleanPlaces(options: options) }
    }

    /// Whether the background tool behind `process` can be stopped now. Read-only and ungated.
    public nonisolated func cleanToolState(_ process: String) async -> FfiToolState {
        let session = self.session
        return await Self.onQueue(Self.ioQueue) { session.cleanToolState(process: process) }
    }

    /// Stops that tool with its own command, unless a build uses it. Takes the write gate; cleans nothing.
    public nonisolated func cleanStopTool(_ process: String) async throws -> FfiToolStop {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) { try session.cleanStopTool(process: process) }
    }

    /// Builds the trusted preview from discovered candidate IDs. `mode` decides whether Rebuilt automatically and Project
    /// build output are deleted for good or moved to the Trash; Rust freezes it in the preview. No gate.
    public nonisolated func cleanPreview(_ candidateIds: [String], mode: FfiDeleteMode) async throws -> FfiPreview {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) {
            try session.cleanPreviewWithMode(candidateIds: candidateIds, mode: mode)
        }
    }

    /// What a Clean with nobody watching may take from the home's last scan, picked by core: all of it bound for the Trash, or all of it
    /// deleted for good, by `mode`, without the `skipping` categories; nil when that is nothing.
    public nonisolated func cleanPreviewUnattended(mode: FfiDeleteMode, skipping: [String]) async throws -> FfiPreview? {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) { try session.cleanPreviewUnattended(mode: mode, skipping: skipping) }
    }

    /// What of the home's last scan reaches `gapBytes` of free space at the lowest price, picked by core among what is `ticked` and what
    /// the sheet offers (`among`). Read-only and ungated: it ticks and removes nothing.
    public nonisolated func cleanGoal(gapBytes: UInt64, ticked: [String], among: [String], mode: FfiDeleteMode) async throws -> FfiGoalSelection? {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) {
            // Build output counts when it is ticked already, whatever the Projects page knows; core never adds any.
            try session.cleanGoal(gapBytes: gapBytes, startsTicked: ticked, among: among, mode: mode, projects: [])
        }
    }

    /// Saved "always keep" rules, their revision and what they say about each discovered
    /// candidate. Read-only and ungated: an unreadable store is a status, contention is `busy`.
    public nonisolated func cleanProtection() async throws -> FfiProtection {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) { try session.cleanProtection() }
    }

    /// Saves a rule for a discovered candidate at the revision last loaded. Takes the gate.
    public nonisolated func cleanKeep(_ candidateId: String,
                                      expectedRevision: UInt64) async throws -> FfiProtection {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) {
            try session.cleanKeep(candidateId: candidateId, expectedRevision: expectedRevision)
        }
    }

    /// Removes a saved rule by ID at the revision last loaded. Takes the gate.
    public nonisolated func cleanUnkeep(_ ruleId: String,
                                        expectedRevision: UInt64) async throws -> FfiProtection {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) {
            try session.cleanUnkeep(ruleId: ruleId, expectedRevision: expectedRevision)
        }
    }

    /// Runs a confirmed preview as it says: deletes, prunes, requests removal, empties the Trash or moves to the Trash.
    /// Takes the gate. Items needing administrator rights wait on one macOS authentication dialog with no timeout, so this
    /// stays off the actor and sampling continues.
    public nonisolated func cleanRemove(_ previewId: String, token: CancellationToken,
                                        progress: any ProgressListener) async throws -> FfiRemovalReport {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) {
            try session.cleanRemove(previewId: previewId, token: token, progress: progress)
        }
    }

    /// `cleanRemove`, deleting `forGood` for good in place of moving them to the Trash: only items the preview marks `canSkipTrash`.
    public nonisolated func cleanRemove(_ previewId: String, forGood: [String], token: CancellationToken,
                                        progress: any ProgressListener) async throws -> FfiRemovalReport {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) {
            try session.cleanRemoveForGood(previewId: previewId, forGood: forGood, token: token, progress: progress)
        }
    }

    /// Whether Smart Clean's runs are also kept on disk for 30 days, so a later launch can put them back.
    public nonisolated func cleanKeepPutBack(_ on: Bool) async {
        let session = self.session
        await Self.onQueue(Self.ioQueue) { session.cleanKeepPutBack(on: on) }
    }

    /// Smart Clean's runs of the last 30 days with something that may still be in the Trash, newest first. Read-only.
    public nonisolated func cleanPutBackRuns() async -> [FfiPutBackRun] {
        let session = self.session
        return await Self.onQueue(Self.ioQueue) { session.cleanPutBackRuns() }
    }

    /// What a run (`FfiRemovalReport.putBackRun`) left in the Trash, looked for there now; nil for a run core does not know. Read-only.
    public nonisolated func cleanPutBackRun(_ runId: String) async -> FfiPutBackRun? {
        let session = self.session
        return await Self.onQueue(Self.ioQueue) { session.cleanPutBackRun(runId: runId) }
    }

    /// Puts items of a run back where they were; core replaces nothing and says why an item stayed.
    public nonisolated func cleanPutBack(_ runId: String, items: [String]) async throws -> FfiPutBackReport {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) { try session.cleanPutBack(runId: runId, itemIds: items) }
    }

    /// Read-only size tree of one folder; drill down by scanning a child path. Off this actor
    /// so sampling continues; it takes the session gate, so an overlap gets `busy`. A cancelled
    /// scan throws `cancelled` and returns no partial tree.
    public nonisolated func storageScan(_ root: String, token: CancellationToken,
                                        progress: any ProgressListener) async throws -> FfiStorageReport {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) {
            try session.storageScan(root: root, token: token, progress: progress)
        }
    }

    /// Why the startup disk is full: the volume figures, then a read-only walk of the Data
    /// volume in private bytes. Off this actor so sampling continues; it holds Storage's scan slot, so a folder scan or a write elsewhere
    /// makes it `busy`. A cancelled walk throws `cancelled` and returns nothing partial.
    public nonisolated func diskBreakdown(token: CancellationToken, progress: any ProgressListener) async throws -> FfiDiskBreakdown {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) {
            try session.diskBreakdown(token: token, progress: progress)
        }
    }

    /// Read-only scan for Large Files (installers whose app is in Applications). Off this actor so sampling continues;
    /// it takes the session gate, so an overlap gets `busy`. A cancelled scan throws `cancelled` and changes nothing.
    /// With a `root` (a folder inside the home) core lists only what lies inside it, and a move reaches only those files.
    /// `groups34MinBytes` is where groups 3 and 4 start listing (LV-L5): the app asks for core's floor and filters its own list, so a
    /// change of the size filter keeps the picks; core refuses a value under the floor before anything is scanned.
    /// The scan searches git projects and lists files of any age (spec 2026-12-25-large-files-wider-scan). `mediaLibraries` also measures the
    /// Photos, Music and TV libraries, which without Full Disk Access makes macOS ask the person.
    public nonisolated func largeFilesScan(root: String?, groups34MinBytes: UInt64, mediaLibraries: Bool, token: CancellationToken,
                                           progress: any ProgressListener) async throws -> FfiLargeFilesScan {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) {
            try session.largeFilesScanWith(options: FfiLargeFilesScanOptions(root: root, groups34MinBytes: groups34MinBytes, wider: true,
                                                                             mediaLibraries: mediaLibraries),
                                           token: token, progress: progress)
        }
    }

    /// The folders every later Smart Clean, Large Files and Duplicates scan leaves alone. At once, off no queue: a scan started after it
    /// has the list. It drops what core had listed and previewed for them. `Busy` while a scan or a write runs, and the list is unchanged.
    public nonisolated func setLeftOutFolders(_ folders: [String]) throws {
        try session.setLeftOutFolders(folders: folders)
    }

    /// What the next scan does with each folder added to where projects are looked for. Read-only; it can list the home, so not from the main actor.
    public nonisolated func checkProjectFolders(_ folders: [String]) -> [FfiProjectFolder] {
        session.checkProjectFolders(folders: folders)
    }

    /// Saves a rule for a path in no scan, at the revision last loaded. Takes the gate.
    public nonisolated func cleanKeepPath(_ path: String, expectedRevision: UInt64) async throws -> FfiProtection {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) { try session.cleanKeepPath(path: path, expectedRevision: expectedRevision) }
    }

    /// Remembers, for 30 days, the repos these agent sessions work in. Reads folders and `.git` entries only, never git, so it may
    /// follow every change of the sessions. Ungated; a failed write keeps the list as it was.
    public nonisolated func worktreeRemember(_ sessions: [FfiAgentProcess]) async {
        let session = self.session
        await Self.onQueue(Self.ioQueue) { try? session.worktreeRemember(sessions: sessions) }
    }

    /// The linked worktrees of the remembered repos with one status each; sizes only where core's cache still holds. Runs
    /// inspect-only git in core, so it stays off the main actor and this one. Read-only and ungated.
    public nonisolated func worktreeList(_ sessions: [FfiAgentProcess]) async throws -> FfiWorktreeList {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) { try session.worktreeList(sessions: sessions) }
    }

    /// The sizes of the last listing's worktrees, measuring only those whose HEAD or index changed. Walks folders. Read-only.
    public nonisolated func worktreeSizes() async -> [FfiWorktreeSize] {
        let session = self.session
        return await Self.onQueue(Self.ioQueue) { session.worktreeSizes() }
    }

    /// What git ignores in each of these listed worktrees and no build brings back, asked before a move is confirmed. Runs inspect-only
    /// git. Read-only and ungated.
    public nonisolated func worktreeIgnored(_ paths: [String]) async -> [FfiWorktreeIgnored] {
        let session = self.session
        return await Self.onQueue(Self.ioQueue) { session.worktreeIgnored(paths: paths) }
    }

    /// The last 20 runs of the Projects sheet, newest first. Reads one small file. Ungated.
    public nonisolated func cleanHistory() async throws -> [FfiCleanRun] {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) { try session.cleanHistory() }
    }

    /// Writes down a run that cleaned build output; worktrees are written by core as they move. Ungated; a failed write loses the line only.
    public nonisolated func cleanHistoryAddBuildOutput(folders: UInt64, projects: UInt64, bytes: UInt64) async {
        let session = self.session
        _ = await Self.onQueue(Self.ioQueue) { try? session.cleanHistoryAddBuildOutput(folders: folders, projects: projects, bytes: bytes) }
    }

    /// Read-only scan of the installed browsers and their profiles: names, accounts, privacy counts and extensions. Core reads the
    /// cookie and history databases from copies, so a running browser is scanned too. It holds core's Browsers scan slot (`busy` beside
    /// a write or another Browsers scan); off this actor so sampling continues. A cancelled scan throws `cancelled` and changes nothing.
    public nonisolated func browsersScan(token: CancellationToken, progress: any ProgressListener) async throws -> FfiBrowsersReport {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) {
            try session.browsersScan(token: token, progress: progress)
        }
    }

    /// The browsers a Browsers scan would list, in its order, without scanning any: core's discovery reads `Local State` and
    /// `profiles.ini` only, never a profile's database, ends no Undo and holds no slot of the gate. Read-only and ungated; off this
    /// actor so sampling continues.
    public nonisolated func browsersDiscover() async throws -> [FfiDiscoveredBrowser] {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) { try session.browsersDiscover() }
    }

    /// Removes one profile's old and tracker cookies and its history older than 90 days, exactly as the Browsers scan `generation`
    /// counted them, after a backup goes to the Trash. Refused while any process of the browser runs. Takes the write gate.
    public nonisolated func browsersCleanPrivacy(generation: UInt64, kind: FfiBrowserKind,
                                                 profileId: String) async throws -> FfiBrowserPrivacyReport {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) {
            try session.browsersCleanPrivacy(generation: generation, kind: kind, profileId: profileId)
        }
    }

    /// Puts back what the privacy clean `undoId` changed, until the profile's next Browsers scan. Takes the write gate.
    public nonisolated func browsersUndoPrivacy(kind: FfiBrowserKind, profileId: String,
                                                undoId: String) async throws -> FfiBrowserUndoReport {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) {
            try session.browsersUndoPrivacy(kind: kind, profileId: profileId, undoId: undoId)
        }
    }

    /// Everything that starts on its own, without the slow signature step: plists, two `launchctl print` and one `print-disabled`.
    /// Read-only; takes the Login Items scan slot. Off this actor so sampling continues.
    public nonisolated func loginItems() async throws -> FfiLoginItemsReport {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) { try session.loginItems() }
    }

    /// The signature step over the last `loginItems` read (`codesign`, seconds for many items, cached by core). Read-only and
    /// ungated, so it never holds up Refresh or a switch.
    /// `background` is a step nobody asked for: it opens nothing in a folder macOS asks about.
    public nonisolated func loginItemSignatures(background: Bool) async -> [FfiLoginItemCheck] {
        let session = self.session
        return await Self.onQueue(Self.ioQueue) { session.loginItemSignatures(background: background) }
    }

    /// Turns one switchable item off (`launchctl disable`, then `bootout` when it should stop now, or out of the Open at Login
    /// list) and reads its state back. A refusal is a result, not an error. Takes the write gate.
    public nonisolated func loginItemTurnOff(_ id: String) async throws -> FfiLoginItemChange {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) { try session.loginItemTurnOff(id: id) }
    }

    /// Turns one item TinySift can switch on again and reads its state back. Takes the write gate.
    public nonisolated func loginItemTurnOn(_ id: String) async throws -> FfiLoginItemChange {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) { try session.loginItemTurnOn(id: id) }
    }

    /// Moves confirmed worktrees of the last listing to the Trash and prunes their repos; core checks each again right before it moves,
    /// against the branch and commit it was confirmed with. A write: it takes the gate, so an overlap gets `busy`. Off this actor so
    /// sampling continues.
    public nonisolated func worktreeMove(_ items: [FfiWorktreeMoveItem], sessions: [FfiAgentProcess], token: CancellationToken,
                                         progress: any ProgressListener) async throws -> FfiWorktreeMoveReport {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) {
            try session.worktreeMove(items: items, sessions: sessions, token: token, progress: progress)
        }
    }

    /// Builds the one-use preview from file IDs of the current scan. Read-only; it never moves anything. No gate.
    public nonisolated func largeFilesPreview(_ fileIds: [String]) async throws -> FfiLargeFilesPreview {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) { try session.largeFilesPreview(fileIds: fileIds) }
    }

    /// Moves a confirmed preview's files to the Trash, once. Takes the gate.
    public nonisolated func largeFilesMove(_ previewId: String, token: CancellationToken,
                                           progress: any ProgressListener) async throws -> FfiLargeFilesMoveReport {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) {
            try session.largeFilesMove(previewId: previewId, token: token, progress: progress)
        }
    }

    /// Forgets the folder scan's list, preview and Undo; the whole home's stay. Ungated, scans and moves nothing.
    public nonisolated func largeFilesDiscardFolder() async {
        let session = self.session
        await Self.onQueue(Self.ioQueue) { session.largeFilesDiscardFolder() }
    }

    /// Puts the files of a move back where they were; nothing is replaced. Takes the gate.
    public nonisolated func largeFilesUndo(_ moveId: String) async throws -> FfiLargeFilesUndoReport {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) { try session.largeFilesUndo(moveId: moveId) }
    }

    /// Files with identical bytes, 1 MB and up, in the home (`root` nil) or one folder of it. Read-only: listing, comparing, then
    /// reading; progress names the stage (`list`, `compare`, `read`). Takes the Duplicates scan slot, so a second one or a write gets
    /// `busy`. A folder's list is kept apart from the home's. Off this actor so sampling continues.
    public nonisolated func duplicatesScan(root: String?, token: CancellationToken,
                                           progress: any ProgressListener) async throws -> FfiDuplicatesScan {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) {
            if let root { return try session.duplicatesScanIn(root: root, token: token, progress: progress) }
            return try session.duplicatesScan(token: token, progress: progress)
        }
    }

    /// What a pick frees, per group and in all, with each copy's figure and lock for the chosen keeper. Reads nothing; ungated.
    public nonisolated func duplicatesEvaluate(_ selections: [FfiDuplicatesSelection]) async throws -> FfiDuplicatesEvaluation {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) { try session.duplicatesEvaluate(selections: selections) }
    }

    /// A single-use preview of the picked copies, each group's keeper named; replaces any earlier one. Ungated.
    public nonisolated func duplicatesPreview(_ selections: [FfiDuplicatesSelection]) async throws -> FfiDuplicatesPreview {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) { try session.duplicatesPreview(selections: selections) }
    }

    /// Moves a confirmed preview's copies to the Trash, once, each only while its keeper is still the file the scan saw. Takes the gate.
    public nonisolated func duplicatesMove(_ previewId: String, token: CancellationToken,
                                           progress: any ProgressListener) async throws -> FfiDuplicatesMoveReport {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) {
            try session.duplicatesMove(previewId: previewId, token: token, progress: progress)
        }
    }

    /// Puts the copies of a move back where they were; nothing is replaced. Takes the gate.
    public nonisolated func duplicatesUndo(_ moveId: String) async throws -> FfiDuplicatesUndoReport {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) { try session.duplicatesUndo(moveId: moveId) }
    }

    /// Forgets the folder scan's list, preview and Undo; the home's stay. Ungated.
    public nonisolated func duplicatesDiscardFolder() async {
        let session = self.session
        await Self.onQueue(Self.ioQueue) { session.duplicatesDiscardFolder() }
    }

    /// The images, containers, volumes and build cache of the Docker engine on this Mac. Read-only; takes the Docker scan slot.
    public nonisolated func dockerScan() async throws -> FfiDockerScan {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) { try session.dockerScan() }
    }

    /// Removes the objects picked from the scan `generation`, one at a time. Takes the gate; the scan is spent once.
    public nonisolated func dockerRemove(generation: UInt64, objects: [FfiDockerObject], token: CancellationToken,
                                         listener: any DockerRemovalListener) async throws -> FfiDockerRemoval {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) {
            try session.dockerRemove(generation: generation, objects: objects, token: token, listener: listener)
        }
    }

    /// Installed apps for the Apps screen. Read-only, but it takes the session gate (it sizes every bundle),
    /// so an overlap gets `busy`. It replaces the earlier listing and any uninstall preview.
    public nonisolated func uninstallListApps() async throws -> [FfiInstalledApp] {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) { try session.uninstallListApps() }
    }

    /// The names-first listing for the Applications table: the same records with size 0, each with its kind; the gate is free once
    /// names are read.
    public nonisolated func uninstallListAppNames() async throws -> [FfiNamedApp] {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) { try session.uninstallListAppNames() }
    }

    /// One listed app's size and last use. Read-only, outside the gate; it keeps the listing and any preview.
    public nonisolated func uninstallAppDetails(_ appId: String) async throws -> FfiAppDetails {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) { try session.uninstallAppDetails(appId: appId) }
    }

    /// What apps no longer on this Mac left in `~/Library`. Read-only; it holds a scan slot of its own. `withContainers` only with Full Disk
    /// Access, or macOS asks the person.
    public nonisolated func uninstallGoneApps(withContainers: Bool, token: CancellationToken) async throws -> FfiGoneApps {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) { try session.uninstallGoneApps(withContainers: withContainers, token: token) }
    }

    /// Builds the one-use uninstall preview for a listed app ID. Read-only; it never moves anything. `byName` also looks for the
    /// folders the app keeps under its own name; `homebrew` lets an app Homebrew installed be reviewed.
    public nonisolated func uninstallPreview(_ appId: String, byName: Bool, homebrew: Bool) async throws -> FfiUninstallPreview {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) { try session.uninstallPreview(appId: appId, byName: byName, homebrew: homebrew) }
    }

    /// Moves what the chosen apps of a listing left to the Trash. Core scans again first and spends the listing.
    public nonisolated func uninstallMoveLeftovers(_ listingId: String, appIds: [String], token: CancellationToken,
                                                   progress: any ProgressListener) async throws -> FfiUninstallReport {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) {
            try session.uninstallMoveLeftovers(listingId: listingId, appIds: appIds, token: token, progress: progress)
        }
    }

    /// Moves the confirmed preview items to the Trash through Finder. Takes the gate; the preview is spent once.
    public nonisolated func uninstallExecute(_ previewId: String, itemIds: [String], token: CancellationToken,
                                             progress: any ProgressListener) async throws -> FfiUninstallReport {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) {
            try session.uninstallExecute(previewId: previewId, selectedItemIds: itemIds, token: token, progress: progress)
        }
    }

    /// Runs Homebrew again for the app the last uninstall moved to the Trash and Homebrew still lists. Takes the gate; the app itself is
    /// not touched.
    public nonisolated func uninstallRetryHomebrew() async throws -> FfiHomebrewRemoval {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) { try session.uninstallRetryHomebrew() }
    }

    /// Whether Homebrew is on this Mac, and which `brew.env` settings override how TinySift runs it. Ungated.
    public nonisolated func caskHomebrewStatus() async -> FfiHomebrewStatus {
        let session = self.session
        return await Self.onQueue(Self.ioQueue) { session.caskHomebrewStatus() }
    }

    /// The bundled app list, marked with what the Mac has. Takes the gate (it reads every bundle), so an overlap gets `busy`.
    public nonisolated func caskCatalogue() async throws -> [FfiCaskCatalogueApp] {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) { try session.caskCatalogue() }
    }

    /// Homebrew's outdated casks. Takes the gate; it replaces the earlier list and any cask preview.
    public nonisolated func caskOutdated() async throws -> [FfiOutdatedCask] {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) { try session.caskOutdated() }
    }

    /// `brew update`: refreshes Homebrew's index, for the background update check. Holds the cask scan slot for the whole run and
    /// has no cancel; contention answers `deferred`, a lost network or a timeout `ended`. Throws only when there is no Homebrew.
    public nonisolated func caskRefreshIndex() async throws -> FfiIndexRefresh {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) { try session.caskRefreshIndex() }
    }

    /// Builds the one-use install preview for a catalogue token. Read-only; it installs nothing.
    public nonisolated func caskInstallPreview(_ token: String) async throws -> FfiCaskPreview {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) { try session.caskInstallPreview(token: token) }
    }

    /// Builds the one-use update preview for tokens from the last `caskOutdated`. Read-only.
    public nonisolated func caskUpdatePreview(_ tokens: [String]) async throws -> FfiCaskPreview {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) { try session.caskUpdatePreview(tokens: tokens) }
    }

    /// Runs the confirmed preview's tokens through `brew`, one at a time in the preview's order. Takes the gate. A refusal
    /// before the run starts (an open app, a password prompt) leaves the preview unspent; once accepted it is spent. Off this
    /// actor: a download can take minutes and sampling continues.
    public nonisolated func caskExecute(_ previewId: String, tokens: [String], token: CancellationToken,
                                        progress: any CaskProgressListener) async throws -> FfiCaskReport {
        let session = self.session
        return try await Self.onQueueThrowing(Self.ioQueue) {
            try session.caskExecute(previewId: previewId, selectedTokens: tokens, token: token, progress: progress)
        }
    }

    /// Startup-volume capacity, or nil when no trustworthy sample exists (never zero). A quick, ungated read.
    public nonisolated func diskCapacity() async -> FfiDiskCapacity? {
        await Self.onQueue(Self.telemetryQueue) { TinyEngine.diskCapacity() }
    }

    /// What the home's Trash holds, or why that is not known. Read-only and ungated; it walks the Trash.
    public nonisolated func trashReading() async -> FfiTrashReading {
        await Self.onQueue(Self.ioQueue) { TinyEngine.trashReading() }
    }

    /// What the home's Trash holds that arrived before `date`, or nil when it cannot be read. An ungated, read-only walk of the Trash.
    public nonisolated func trashOlder(than date: Date) async -> FfiTrashOlder? {
        let before = Int64(date.timeIntervalSince1970.rounded(.down))
        return await Self.onQueue(Self.ioQueue) { TinyEngine.trashOlderThan(before: before) }
    }

    static func requireCurrent(_ identity: ProcessIdentity, in snapshot: FfiProcessSnapshot) throws {
        guard snapshot.processes.contains(where: { $0.identity == identity }) else {
            throw EngineError.identityChanged
        }
    }
}

extension FfiTerminateTarget {
    /// The process exactly as the user saw it when confirming.
    public init(_ process: FfiProcessInfo) {
        self.init(pid: process.pid, startTime: process.startTime, name: process.name,
                  executablePath: process.executablePath)
    }
}

extension FfiProcessInfo: Identifiable {
    public var id: ProcessIdentity { identity }
}
