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

/// Serial actor keeps blocking FFI calls off the main actor. No detached tasks or worker processes.
public actor Engine {
    /// One session per app: its operation gate must see every mutation.
    private let session = TinySession()
    private var lastSample: TimeInterval = 0
    private static let minimumSampleInterval: TimeInterval = 0.25

    public init() {}

    public func list() throws -> FfiProcessSnapshot {
        try Task.checkCancellation()
        defer { lastSample = ProcessInfo.processInfo.systemUptime }
        return try readySession().processList()
    }

    public func detail(_ identity: ProcessIdentity) throws -> FfiProcessDetail {
        try Task.checkCancellation()
        defer { lastSample = ProcessInfo.processInfo.systemUptime }
        let result = try readySession().processDetail(pid: identity.pid)
        guard result.process.identity == identity else { throw EngineError.identityChanged }
        // lsof runs after the first snapshot. Revalidate with an O(1) libproc
        // identity check instead of re-walking the whole process table.
        guard session.processIdentityAlive(pid: identity.pid, startTime: identity.startTime) else {
            throw EngineError.identityChanged
        }
        return result
    }

    /// Read-only `lsof` probe followed by a sample, so it keeps the sampling spacing.
    public func listeners() throws -> FfiListeners {
        try Task.checkCancellation()
        defer { lastSample = ProcessInfo.processInfo.systemUptime }
        return try readySession().processListeners()
    }

    /// Whole-machine usage without a process walk, for the menu bar's background record. Off this actor so it never
    /// waits for a process sample; core keeps this reader apart from the process sampler's CPU intervals. CPU reads
    /// warming up on the first call.
    @concurrent public nonisolated func machineUsage() async -> FfiSystemUsage {
        session.machineUsage()
    }

    /// Only these processes, for the open detail panel's reads between full ones (SP96). Core measures a PID's CPU from its third
    /// consecutive read, so the first two come back unmeasured. Off this actor: core keeps these CPU intervals apart from the full
    /// read's.
    @concurrent public nonisolated func listFor(_ pids: [UInt32]) async -> [FfiProcessInfo] {
        session.processListFor(pids: pids)
    }

    /// Working directories of the given processes, for naming agent sessions. Read-only and ungated, one syscall per PID.
    @concurrent public nonisolated func workingDirectories(_ pids: [UInt32]) async -> [UInt32: String] {
        Dictionary(session.processWorkingDirectories(pids: pids).compactMap { entry in entry.path.map { (entry.pid, $0) } },
                   uniquingKeysWith: { first, _ in first })
    }

    /// Signals one confirmed process. Runs off both the main actor and this actor:
    /// the up to two-second settle must not stall sampling. Core takes no session
    /// gate for a signal, so a running scan never refuses it.
    @concurrent public nonisolated func terminate(_ target: FfiTerminateTarget,
                                                  kind: FfiTerminateKind) async throws -> FfiTerminateOutcome {
        try session.processTerminate(target: target, kind: kind)
    }

    /// Read-only cleanup scan. Off this actor so process sampling continues;
    /// it takes the session gate, so an overlapping mutation gets `busy`.
    @concurrent public nonisolated func cleanDiscover(_ options: FfiCleanOptions, token: CancellationToken,
                                                      progress: any ProgressListener) async throws -> FfiDiscovery {
        try session.cleanDiscover(options: options, token: token, progress: progress)
    }

    /// Smart Clean's scan of one folder of the home (FS1, FS2): only the build-output categories,
    /// walked from `root`. Core checks the folder first and keeps the result apart from the whole home's (FS10), so both stay previewable;
    /// `cleanPreview` and `cleanRemove` find the scan by its IDs.
    @concurrent public nonisolated func cleanDiscoverIn(_ root: String, options: FfiCleanOptions, token: CancellationToken,
                                                        progress: any ProgressListener) async throws -> FfiDiscovery {
        try session.cleanDiscoverIn(root: root, options: options, token: token, progress: progress)
    }

    /// `cleanProtection` about the folder scan's candidates. Read-only and ungated.
    @concurrent public nonisolated func cleanFolderProtection() async throws -> FfiProtection {
        try session.cleanFolderProtection()
    }

    /// `cleanUnkeep`, answering about the folder scan's candidates. Takes the gate.
    @concurrent public nonisolated func cleanFolderUnkeep(_ ruleId: String,
                                                          expectedRevision: UInt64) async throws -> FfiProtection {
        try session.cleanFolderUnkeep(ruleId: ruleId, expectedRevision: expectedRevision)
    }

    /// Forgets the folder scan and its preview; the whole home's results stay. Ungated, scans nothing.
    @concurrent public nonisolated func cleanDiscardFolder() async {
        session.cleanDiscardFolder()
    }

    /// The categories a scan with these options checks, without scanning. Read-only and ungated.
    @concurrent public nonisolated func cleanPlaces(_ options: FfiCleanOptions) async throws -> [FfiCleanPlace] {
        session.cleanPlaces(options: options)
    }

    /// Builds the trusted preview from discovered candidate IDs. `mode` decides whether Rebuilt automatically and Project
    /// build output are deleted for good or moved to the Trash; Rust freezes it in the preview. No gate.
    @concurrent public nonisolated func cleanPreview(_ candidateIds: [String], mode: FfiDeleteMode) async throws -> FfiPreview {
        try session.cleanPreviewWithMode(candidateIds: candidateIds, mode: mode)
    }

    /// Saved "always keep" rules, their revision and what they say about each discovered
    /// candidate. Read-only and ungated: an unreadable store is a status, contention is `busy`.
    @concurrent public nonisolated func cleanProtection() async throws -> FfiProtection {
        try session.cleanProtection()
    }

    /// Saves a rule for a discovered candidate at the revision last loaded. Takes the gate.
    @concurrent public nonisolated func cleanKeep(_ candidateId: String,
                                                  expectedRevision: UInt64) async throws -> FfiProtection {
        try session.cleanKeep(candidateId: candidateId, expectedRevision: expectedRevision)
    }

    /// Removes a saved rule by ID at the revision last loaded. Takes the gate.
    @concurrent public nonisolated func cleanUnkeep(_ ruleId: String,
                                                    expectedRevision: UInt64) async throws -> FfiProtection {
        try session.cleanUnkeep(ruleId: ruleId, expectedRevision: expectedRevision)
    }

    /// Runs a confirmed preview as it says: deletes, prunes, requests removal, empties the Trash or moves to the Trash.
    /// Takes the gate. Items needing administrator rights wait on one macOS authentication dialog with no timeout, so this
    /// stays off the actor and sampling continues.
    @concurrent public nonisolated func cleanRemove(_ previewId: String, token: CancellationToken,
                                                    progress: any ProgressListener) async throws -> FfiRemovalReport {
        try session.cleanRemove(previewId: previewId, token: token, progress: progress)
    }

    /// Read-only size tree of one folder; drill down by scanning a child path. Off this actor
    /// so sampling continues; it takes the session gate, so an overlap gets `busy`. A cancelled
    /// scan throws `cancelled` and returns no partial tree.
    @concurrent public nonisolated func storageScan(_ root: String, token: CancellationToken,
                                                    progress: any ProgressListener) async throws -> FfiStorageReport {
        try session.storageScan(root: root, token: token, progress: progress)
    }

    /// Why the startup disk is full: the volume figures, then a read-only walk of the Data
    /// volume in private bytes. Off this actor so sampling continues; it holds Storage's scan slot, so a folder scan or a write elsewhere
    /// makes it `busy`. A cancelled walk throws `cancelled` and returns nothing partial.
    @concurrent public nonisolated func diskBreakdown(token: CancellationToken, progress: any ProgressListener) async throws -> FfiDiskBreakdown {
        try session.diskBreakdown(token: token, progress: progress)
    }

    /// Read-only scan for Large Files (installers whose app is in Applications). Off this actor so sampling continues;
    /// it takes the session gate, so an overlap gets `busy`. A cancelled scan throws `cancelled` and changes nothing.
    /// With a `root` (a folder inside the home) core lists only what lies inside it, and a move reaches only those files.
    /// `groups34MinBytes` is where groups 3 and 4 start listing (LV-L5): the app asks for core's floor and filters its own list, so a
    /// change of the size filter keeps the picks; core refuses a value under the floor before anything is scanned.
    @concurrent public nonisolated func largeFilesScan(root: String?, groups34MinBytes: UInt64, token: CancellationToken,
                                                       progress: any ProgressListener) async throws -> FfiLargeFilesScan {
        try session.largeFilesScanWith(options: FfiLargeFilesScanOptions(root: root, groups34MinBytes: groups34MinBytes),
                                       token: token, progress: progress)
    }

    /// Remembers, for 30 days, the repos these agent sessions work in. Reads folders and `.git` entries only, never git, so it may
    /// follow every change of the sessions. Ungated; a failed write keeps the list as it was.
    @concurrent public nonisolated func worktreeRemember(_ sessions: [FfiAgentProcess]) async {
        try? session.worktreeRemember(sessions: sessions)
    }

    /// The linked worktrees of the remembered repos with one status each; sizes only where core's cache still holds. Runs
    /// inspect-only git in core, so it stays off the main actor and this one. Read-only and ungated.
    @concurrent public nonisolated func worktreeList(_ sessions: [FfiAgentProcess]) async throws -> FfiWorktreeList {
        try session.worktreeList(sessions: sessions)
    }

    /// The sizes of the last listing's worktrees, measuring only those whose HEAD or index changed. Walks folders. Read-only.
    @concurrent public nonisolated func worktreeSizes() async -> [FfiWorktreeSize] {
        session.worktreeSizes()
    }

    /// Read-only scan of the installed browsers and their profiles: names, accounts, privacy counts and extensions. Core reads the
    /// cookie and history databases from copies, so a running browser is scanned too. It holds core's Browsers scan slot (`busy` beside
    /// a write or another Browsers scan); off this actor so sampling continues. A cancelled scan throws `cancelled` and changes nothing.
    @concurrent public nonisolated func browsersScan(token: CancellationToken, progress: any ProgressListener) async throws -> FfiBrowsersReport {
        try session.browsersScan(token: token, progress: progress)
    }

    /// The browsers a Browsers scan would list, in its order, without scanning any: core's discovery reads `Local State` and
    /// `profiles.ini` only, never a profile's database, ends no Undo and holds no slot of the gate. Read-only and ungated; off this
    /// actor so sampling continues.
    @concurrent public nonisolated func browsersDiscover() async throws -> [FfiDiscoveredBrowser] {
        try session.browsersDiscover()
    }

    /// Removes one profile's old and tracker cookies and its history older than 90 days, exactly as the Browsers scan `generation`
    /// counted them, after a backup goes to the Trash. Refused while any process of the browser runs. Takes the write gate.
    @concurrent public nonisolated func browsersCleanPrivacy(generation: UInt64, kind: FfiBrowserKind,
                                                             profileId: String) async throws -> FfiBrowserPrivacyReport {
        try session.browsersCleanPrivacy(generation: generation, kind: kind, profileId: profileId)
    }

    /// Puts back what the privacy clean `undoId` changed, until the profile's next Browsers scan. Takes the write gate.
    @concurrent public nonisolated func browsersUndoPrivacy(kind: FfiBrowserKind, profileId: String,
                                                            undoId: String) async throws -> FfiBrowserUndoReport {
        try session.browsersUndoPrivacy(kind: kind, profileId: profileId, undoId: undoId)
    }

    /// Moves confirmed worktrees of the last listing to the Trash and prunes their repos; core checks each again right before it moves,
    /// against the branch and commit it was confirmed with. A write: it takes the gate, so an overlap gets `busy`. Off this actor so
    /// sampling continues.
    @concurrent public nonisolated func worktreeMove(_ items: [FfiWorktreeMoveItem], sessions: [FfiAgentProcess], token: CancellationToken,
                                                     progress: any ProgressListener) async throws -> FfiWorktreeMoveReport {
        try session.worktreeMove(items: items, sessions: sessions, token: token, progress: progress)
    }

    /// Builds the one-use preview from file IDs of the current scan. Read-only; it never moves anything. No gate.
    @concurrent public nonisolated func largeFilesPreview(_ fileIds: [String]) async throws -> FfiLargeFilesPreview {
        try session.largeFilesPreview(fileIds: fileIds)
    }

    /// Moves a confirmed preview's files to the Trash, once. Takes the gate.
    @concurrent public nonisolated func largeFilesMove(_ previewId: String, token: CancellationToken,
                                                       progress: any ProgressListener) async throws -> FfiLargeFilesMoveReport {
        try session.largeFilesMove(previewId: previewId, token: token, progress: progress)
    }

    /// Forgets the folder scan's list, preview and Undo; the whole home's stay. Ungated, scans and moves nothing.
    @concurrent public nonisolated func largeFilesDiscardFolder() async {
        session.largeFilesDiscardFolder()
    }

    /// Puts the files of a move back where they were; nothing is replaced. Takes the gate.
    @concurrent public nonisolated func largeFilesUndo(_ moveId: String) async throws -> FfiLargeFilesUndoReport {
        try session.largeFilesUndo(moveId: moveId)
    }

    /// Installed apps for the Apps screen. Read-only, but it takes the session gate (it sizes every bundle),
    /// so an overlap gets `busy`. It replaces the earlier listing and any uninstall preview.
    @concurrent public nonisolated func uninstallListApps() async throws -> [FfiInstalledApp] {
        try session.uninstallListApps()
    }

    /// The names-first listing for the Applications table: the same records with size 0, each with its kind; the gate is free once
    /// names are read.
    @concurrent public nonisolated func uninstallListAppNames() async throws -> [FfiNamedApp] {
        try session.uninstallListAppNames()
    }

    /// One listed app's size and last use. Read-only, outside the gate; it keeps the listing and any preview.
    @concurrent public nonisolated func uninstallAppDetails(_ appId: String) async throws -> FfiAppDetails {
        try session.uninstallAppDetails(appId: appId)
    }

    /// Builds the one-use uninstall preview for a listed app ID. Read-only; it never moves anything.
    @concurrent public nonisolated func uninstallPreview(_ appId: String) async throws -> FfiUninstallPreview {
        try session.uninstallPreview(appId: appId)
    }

    /// Moves the confirmed preview items to the Trash through Finder. Takes the gate; the preview is spent once.
    @concurrent public nonisolated func uninstallExecute(_ previewId: String, itemIds: [String], token: CancellationToken,
                                                         progress: any ProgressListener) async throws -> FfiUninstallReport {
        try session.uninstallExecute(previewId: previewId, selectedItemIds: itemIds, token: token, progress: progress)
    }

    /// Whether Homebrew is on this Mac, and which `brew.env` settings override how TinySift runs it. Ungated.
    @concurrent public nonisolated func caskHomebrewStatus() async -> FfiHomebrewStatus {
        session.caskHomebrewStatus()
    }

    /// The bundled app list, marked with what the Mac has. Takes the gate (it reads every bundle), so an overlap gets `busy`.
    @concurrent public nonisolated func caskCatalogue() async throws -> [FfiCaskCatalogueApp] {
        try session.caskCatalogue()
    }

    /// Homebrew's outdated casks. Takes the gate; it replaces the earlier list and any cask preview.
    @concurrent public nonisolated func caskOutdated() async throws -> [FfiOutdatedCask] {
        try session.caskOutdated()
    }

    /// `brew update`: refreshes Homebrew's index, for the background update check. Holds the cask scan slot for the whole run and
    /// has no cancel; contention answers `deferred`, a lost network or a timeout `ended`. Throws only when there is no Homebrew.
    @concurrent public nonisolated func caskRefreshIndex() async throws -> FfiIndexRefresh {
        try session.caskRefreshIndex()
    }

    /// Builds the one-use install preview for a catalogue token. Read-only; it installs nothing.
    @concurrent public nonisolated func caskInstallPreview(_ token: String) async throws -> FfiCaskPreview {
        try session.caskInstallPreview(token: token)
    }

    /// Builds the one-use update preview for tokens from the last `caskOutdated`. Read-only.
    @concurrent public nonisolated func caskUpdatePreview(_ tokens: [String]) async throws -> FfiCaskPreview {
        try session.caskUpdatePreview(tokens: tokens)
    }

    /// Runs the confirmed preview's tokens through `brew`, one at a time in the preview's order. Takes the gate. A refusal
    /// before the run starts (an open app, a password prompt) leaves the preview unspent; once accepted it is spent. Off this
    /// actor: a download can take minutes and sampling continues.
    @concurrent public nonisolated func caskExecute(_ previewId: String, tokens: [String], token: CancellationToken,
                                                    progress: any CaskProgressListener) async throws -> FfiCaskReport {
        try session.caskExecute(previewId: previewId, selectedTokens: tokens, token: token, progress: progress)
    }

    /// Startup-volume capacity, or nil when no trustworthy sample exists (never zero). A quick, ungated read.
    @concurrent public nonisolated func diskCapacity() async -> FfiDiskCapacity? {
        TinyEngine.diskCapacity()
    }

    static func requireCurrent(_ identity: ProcessIdentity, in snapshot: FfiProcessSnapshot) throws {
        guard snapshot.processes.contains(where: { $0.identity == identity }) else {
            throw EngineError.identityChanged
        }
    }

    private func readySession() -> TinySession {
        // sysinfo's CPU warm-up needs three spaced samples, including detail queries.
        // A synchronous bounded wait preserves actor serialization without reentrancy.
        let elapsed = ProcessInfo.processInfo.systemUptime - lastSample
        if elapsed < Self.minimumSampleInterval {
            Thread.sleep(forTimeInterval: Self.minimumSampleInterval - elapsed)
        }
        return session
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
