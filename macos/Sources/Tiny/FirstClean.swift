import Foundation
import Observation
import TinyEngine

// The first clean in the welcome (spec 2026-12-24-onboarding-and-tour, Part C): one card that welcomes, scans, shows what it found, cleans and
// says what was freed, in place. Logic only. The card holds no figure of its own: what it draws follows Smart Clean's scan and run, and its
// buttons are Smart Clean's own, so nothing is removed but by its Clean and then the app's one confirmation.
//
// Public API
//   FirstCleanSwitch                 on in development and canary builds only
//   FirstClean                       where the card stands, and the clean it started
//   FirstClean.looks(in:)            the categories a scan reads before Full Disk Access with no question from macOS
//   FirstCleanFound.make(clean:)     what its result lists: exactly what is ticked
//   AppState.firstCleanStage         what the card draws now; nil when it is not up
//   AppState.startWelcome(), resumeWelcome(), firstClean…()
//   CleanState.firstLookScan()       the scan before Full Disk Access

/// Whether the welcome is the first clean instead of the five cards (`GuidedClean`): on in development and canary builds, where the Develop
/// menu turns it off and on; off in a release until the owner says it is on. Checks set `override`.
enum FirstCleanSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.firstClean) }
}

@MainActor @Observable final class FirstClean {
    /// What the person chose last: nothing yet, to look at this Mac, or to give Full Disk Access.
    enum Step: Equatable, Sendable { case welcome, look, access }
    enum Stage: Equatable, Sendable { case welcome, scanning, found, access, cleaning, done }

    /// When System Settings was opened from the card: macOS may quit and reopen TinySift, which then goes on from it.
    nonisolated static let resumeKey = "firstCleanResumes"
    /// A clean started from the card's result: the low space watch may then look where the first look did.
    nonisolated static let cleanedKey = "firstCleanCleaned"

    private(set) var step: Step?
    /// The clean this card started, which it reports.
    fileprivate(set) var run: UUID?
    /// Why the scan asked for did not start.
    fileprivate(set) var refusal: String?
    /// The card's last scan was asked for with Full Disk Access: access that comes later than it starts another.
    fileprivate(set) var scannedWithAccess = false
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults) { self.defaults = defaults }

    func go(to step: Step) {
        self.step = step
        run = nil
        refusal = nil
    }

    func end() {
        step = nil
        run = nil
        refusal = nil
        defaults.removeObject(forKey: Self.resumeKey)
    }

    func keepForRelaunch(now: Date = Date()) { defaults.set(now, forKey: Self.resumeKey) }

    /// Back from the access card: a later launch is not about it.
    func forgetRelaunch() { defaults.removeObject(forKey: Self.resumeKey) }

    var hasCleaned: Bool { defaults.bool(forKey: Self.cleanedKey) }

    fileprivate func started(_ run: UUID) {
        self.run = run
        defaults.set(true, forKey: Self.cleanedKey)
    }

    /// At launch, once: whether the card goes on, while the relaunch is as recent as a kept scan may be.
    func takeResume(now: Date = Date()) -> Bool {
        defer { defaults.removeObject(forKey: Self.resumeKey) }
        guard let at = defaults.object(forKey: Self.resumeKey) as? Date else { return false }
        return (0...PermissionsState.pendingScanLifetime).contains(now.timeIntervalSince(at))
    }

    /// macOS asks about Downloads, Desktop and Documents one by one when a scan without Full Disk Access reads them. These do: old downloads and
    /// screenshots, and all that looks for projects (build output, the versions projects pin, the packages they share).
    nonisolated static let asksAboutFolders: Set<String> = ["downloads-old", "screenshots-old", "node-modules", "rust-targets", "build-folders",
                                                            "python-caches", "nvm-versions", "rustup-toolchains", "pnpm"]
    /// Nothing of these can be read without Full Disk Access.
    nonisolated static let needsAccess: Set<String> = ["trash", "mail-attachments"]

    /// macOS asks before these read other apps' containers (Telegram; Music and Netflix), and core leaves only its own container kinds alone.
    nonisolated static let readsOtherApps: Set<String> = ["chat-caches", "streaming-caches"]
    nonisolated static let leavesOut = asksAboutFolders.union(needsAccess).union(readsOtherApps)

    nonisolated static func looks(in ids: [String]) -> [String] { ids.filter { !leavesOut.contains($0) } }
}

/// What the card's result lists: the groups with something ticked, each with its ticked part, which add up to what Clean takes.
struct FirstCleanFound: Equatable {
    struct Group: Equatable, Identifiable {
        let id: String
        let name: String
        let symbol: String
        let size: String
    }

    struct Item: Equatable, Identifiable {
        let id: String
        let name: String
        let size: String
    }

    let figure: String
    let groups: [Group]
    /// All that is ticked is made again by itself, by the confirmation's own rule (`CleanState.rebuildsItself`).
    let comesBack: Bool
    /// Something was found that the person has to tick themselves.
    let findsMore: Bool

    var isReady: Bool { !groups.isEmpty }

    @MainActor static func make(clean: CleanState) -> FirstCleanFound {
        let layout = SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis)
        let ticked = layout.cards.filter { $0.selectedBytes > 0 }.sorted { $0.selectedBytes > $1.selectedBytes }
        let taken = layout.selection.candidateIDs
        let stays = clean.categories.contains { category in
            let rebuilds = CleanState.rebuildsItself(category)
            return category.candidates.contains { taken.contains($0.id) && !(rebuilds && CleanState.rebuildsItself($0)) }
        }
        return FirstCleanFound(figure: layout.sum.text,
                               groups: ticked.map { Group(id: $0.id, name: $0.name, symbol: SmartCleanGroupSymbol.of($0.id), size: $0.selected.text) },
                               comesBack: !stays, findsMore: layout.cards.contains { $0.availableBytes > 0 && $0.selectedBytes == 0 })
    }

    /// An open group's ticked items, largest first.
    @MainActor static func items(of group: String, clean: CleanState, home: String = NSHomeDirectory()) -> [Item] {
        (BoardReviewItems(clean: clean, cardID: group, home: home)?.items ?? [])
            .filter { $0.tickable && $0.mark(clean.selection) != .off }
            .map { Item(id: $0.id, name: $0.face.title.isEmpty ? $0.row.name : $0.face.title, size: $0.row.size) }
    }
}

/// Everything the card draws at one moment.
struct FirstCleanModel: Equatable {
    /// A scan or a clean at work: its figure, the words under it, the bar and the line under that.
    struct Work: Equatable {
        let figure: String
        let words: String
        let share: Double
        let line: String
        /// Stop reaches it: not behind macOS's password dialog, nor once it was pressed.
        var stops = true
    }

    enum Body: Equatable {
        case welcome
        case scanning(Work)
        /// `asksAccess`: the places it left out can still be added. `held`: why Clean waits.
        /// `rescans`: only a new scan can go on, so it is the card's button.
        case found(FirstCleanFound, asksAccess: Bool, held: String?, rescans: Bool = false)
        /// `relaunches`: System Settings was opened and access still does not read as granted.
        case access(relaunches: Bool)
        case cleaning(Work)
        case done(BoardResult, lowSpace: LowSpaceInviteRow?)
    }

    let body: Body
    /// What went wrong, in the place of the card's line.
    var note: String?

    /// What else the run left to say, in one line over `Show Details`: why it stopped, what stayed, what still waits in the Trash.
    static func detail(of result: BoardResult) -> String? {
        if let warning = result.notes.first(where: \.warns) { return warning.text }
        if let stayed = result.stayed.first { return result.stayed.count == 1 ? stayed.sentence : FirstCleanCopy.someStayed }
        return result.trashStep ?? result.notes.first?.text
    }
}

enum FirstCleanCopy {
    static let welcomeTitle = "See what you can clean"
    static let promise = "Nothing is deleted until you confirm."
    static let scan = "Scan This Mac"
    static let scanAgain = "Scan Again"
    static let skip = "Skip"
    static let stop = "Stop"
    static let foundSoFar = "found so far"
    static let ready = "ready to clean"
    static let readyComesBack = "ready to clean, and your apps make it again"
    static let nothingTitle = "Nothing to clean"
    static let nothingLine = "TinySift found nothing it can clear safely."
    static let pickTitle = "Nothing is selected yet"
    static let pickLine = "TinySift found more that only you can decide about."
    static let review = "Review"
    static let moreLine = "Trash, Safari and more apps need your permission."
    static let findMore = "Find More"
    static let accessTitle = "Allow Full Disk Access"
    static let accessLine = "TinySift can then look in the places it skipped."
    static let back = "Back"
    static let cleaned = "cleaned so far"
    static let done = "Done"
    static let details = "Show Details"
    static let someStayed = "Some items could not be cleaned."
    static let busy = "TinySift is busy. Try again in a moment."

    static func clean(_ figure: String) -> String { "Clean \(figure)…" }
    static func looking(_ place: String?) -> String { place.map { "Looking in \($0)" } ?? "Looking around" }
}

extension AppState {
    /// What the card draws now: none over a sheet or a permission guide, as the five cards (`guidedCard`).
    var firstCleanStage: FirstClean.Stage? {
        guard boardSheet == nil, permissions.sheet == nil, let step = firstClean.step else { return nil }
        switch step {
        case .welcome: return .welcome
        case .access: return .access
        case .look:
            switch clean.phase {
            case .scanning: return .scanning
            case .executing: return .cleaning
            default: break
            }
            if let run = firstClean.run, clean.reportRun == run { return .done }
            // Stopped or failed before anything was read.
            return clean.discovery == nil ? .welcome : .found
        }
    }

    /// A welcome covers the board, whichever it is.
    var guidedCovers: Bool { guidedCard != nil || firstCleanStage != nil }

    /// What went wrong, in the words the Smart Clean sheet says it.
    var firstCleanNote: String? {
        guard firstClean.step == .look else { return nil }
        if let refusal = firstClean.refusal { return refusal }
        if clean.stoppedScanSaid { return nil }
        return clean.error?.message ?? clean.scanFailure
    }

    /// The card at `now`; nil when it is not up. `note` is the access card's own (`GuidedCleanHost`), `permission` what macOS says of notifications.
    func firstCleanModel(now: Date, relaunches: Bool = false, note: String? = nil, permission: NotificationPermission? = nil) -> FirstCleanModel? {
        switch firstCleanStage {
        case nil: return nil
        case .welcome: return FirstCleanModel(body: .welcome, note: firstCleanNote)
        case .access: return FirstCleanModel(body: .access(relaunches: relaunches), note: note)
        case .scanning:
            // `scanTracker` is not observed; reading `progress` redraws the card on each of core's updates.
            _ = clean.progress
            let tracker = clean.scanTracker
            return FirstCleanModel(body: .scanning(.init(figure: CleanCopy.bytes(tracker.foundBytes ?? 0), words: FirstCleanCopy.foundSoFar,
                                                         share: tracker.fraction, line: FirstCleanCopy.looking(tracker.line.place))))
        case .found:
            let found = FirstCleanFound.make(clean: clean)
            let removal = SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis).selection
            let held = found.isReady ? BoardReviewClean.held(BoardReviewClean.scope(removal: removal, clean: clean), clean: clean, busy: actions.isRunning) : nil
            return FirstCleanModel(body: .found(found, asksAccess: !guidedHasAccess || !firstClean.scannedWithAccess || clean.firstLook != nil, held: held,
                                                 rescans: clean.error?.needsRescan == true), note: firstCleanNote)
        case .cleaning:
            let list = boardCleanList(now: now)
            return FirstCleanModel(body: .cleaning(.init(figure: list?.figure ?? CleanCopy.bytes(0), words: FirstCleanCopy.cleaned, share: list?.level ?? 0,
                                                         line: list?.line ?? CleanCopy.cleaning, stops: list?.stopHeld == false)))
        case .done:
            guard let result = boardResult(now: now) else { return FirstCleanModel(body: .welcome) }
            return FirstCleanModel(body: .done(result, lowSpace: lowSpaceInvite.row(for: result, run: clean.reportRun, settings: settings, permission: permission)))
        }
    }

    /// The first launch, and `Show Welcome`.
    func startWelcome() {
        if FirstCleanSwitch.isOn { firstClean.go(to: .welcome) } else { guided.go(to: .welcome) }
    }

    /// At launch, once: macOS quit and reopened TinySift in the middle of its access card. With access the scan it was given for starts in the
    /// card; without, the card stands again. The five cards go on the same way, but leave the board with access.
    /// `yielding`: another scan goes on at this launch, so the card only forgets that it was to come back.
    func resumeWelcome(now: Date = Date(), yielding: Bool = false) {
        guard !yielding else {
            firstClean.forgetRelaunch()
            _ = guided.takeResume(now: now)
            return
        }
        if FirstCleanSwitch.isOn {
            guard firstClean.takeResume(now: now) else { return }
            if guidedHasAccess { firstCleanScan() } else { firstClean.go(to: .access) }
        } else if guided.takeResume(now: now) == .access, !guidedHasAccess {
            guided.go(to: .access)
        }
    }

    /// `Scan This Mac`: the whole Smart Clean with Full Disk Access; without it, what macOS asks nothing about.
    func firstCleanScan() {
        firstClean.go(to: .look)
        let started = boardScanSmartClean(opensSheet: false, firstLook: !guidedHasAccess)
        let refused = started == nil && clean.phase != .scanning && clean.phase != .executing
        if refused { firstClean.refusal = clean.scanBlockedReason ?? FirstCleanCopy.busy }
        firstClean.scannedWithAccess = guidedHasAccess && !refused
    }

    func firstCleanFindMore() {
        dropCardCleans()
        firstClean.go(to: .access)
    }

    /// `Back` on the access card: what was found, or the welcome.
    func firstCleanBack() {
        firstClean.forgetRelaunch()
        permissions.dismiss()
        firstClean.go(to: .look)
    }

    /// `Open System Settings`. macOS may quit and reopen TinySift once access is granted.
    func firstCleanOpenSettings() {
        firstClean.keepForRelaunch()
        permissions.openSystemSettings(.fullDiskAccess)
    }

    /// Access came while its card stood, or the result was scanned without it: the whole scan runs, in the card. Never under a Clean being
    /// asked about, whose confirmation a scan would empty, nor after a Stop or over a clean's failure, which the card still has to say. What
    /// holds a scan back holds this one until it is over.
    var firstCleanOwesScan: Bool {
        guard guidedHasAccess, !clean.isAsking, !clean.reviewing, clean.scanBlockedReason == nil else { return false }
        switch firstCleanStage {
        case .access: return true
        case .found:
            return !firstClean.scannedWithAccess && firstClean.run == nil && clean.error == nil && !clean.scanCancelled
                && !boardCleanAsks.contains { $0.ask.isWaiting }
        default: return false
        }
    }

    func firstCleanAccessChanged() {
        if firstCleanOwesScan { firstCleanScan() }
    }

    func firstCleanStarted(_ run: UUID) {
        if firstClean.step == .look { firstClean.started(run) }
    }

    /// The run's end is the card's to say: what it freed, or why it threw over the result it still shows.
    func firstCleanShows(_ run: UUID) -> Bool { firstClean.step == .look && firstClean.run == run }

    /// A scan starting by itself behind a closed window clears the report a finished card still shows: the card goes with it.
    func firstCleanGivesWay() {
        if firstCleanStage == .done { firstCleanEnd() }
    }

    /// A Clean pressed on the card, its confirmation not up yet, goes with the page it was pressed on.
    private func dropCardCleans() {
        for asked in boardCleanAsks where asked.sheet == nil { asked.ask.drop() }
    }

    /// `Skip`, `Not Now`, `Done`, Esc. A Clean whose confirmation is not up yet goes with the card it was pressed on.
    func firstCleanEnd() {
        firstClean.end()
        dropCardCleans()
        if permissions.sheet == nil { permissions.dismiss() }
        glowAfterSheet()
    }
}

extension CleanState {
    /// Smart Clean's scan without what macOS would ask about or keep from it. The rest stays not scanned, so the next Smart Clean scan still
    /// asks about Full Disk Access and reads everything.
    @discardableResult
    func firstLookScan(selecting: Bool = true) -> Task<Void, Never>? {
        let ids = FirstClean.looks(in: smartScanIDs)
        let before = firstLook, waits = phase == .scanning || phase == .executing
        // Before the scan, which reads it; a queued one reads it once it starts.
        if !smartScanSet.isSubset(of: scopeLedger.covered) { firstLook = Set(ids) }
        let task = scan(categoryIDs: ids, selecting: selecting)
        if task == nil, firstLookReplaced == nil { firstLookReplaced = .some(before) }
        if !waits { forgetQueuedFirstLook() }
        return task
    }

    /// The first look that waited never ran; does nothing once it did.
    func forgetQueuedFirstLook() {
        if let before = firstLookReplaced { firstLook = before }
        firstLookReplaced = nil
    }

    /// What Smart Clean's results stand on: its whole scan, or the first look's part of it.
    var smartWantedSet: Set<String> { firstLook.map { $0.intersection(smartScanSet) } ?? smartScanSet }
}
