import SwiftUI

// Smart Clean's hub in look v2 (LV-S4, LV-B1, LV-C3, LV-C4, LV-I3; owner items 25 to 28). Look v2 mock
// `.hero0.sm2` on `view=sidle|sscan|sclean|sdone`: the
// broom inside the 140 pt ring (`LookRingHub`), centred in the main column, no card, and under it the state's own lines.
// Idle: `Scan this Mac` (or `Waiting` while a pressed scan waits), its line, `Start Scan` as the page's one filled button, the read-only
// line. Scanning: Found, Places checked, Elapsed; Stop; the placeholder. Cleaning: the
// ring fills in the action blue; the processed figure `of` what was confirmed; the run's line. Done: the ring full, green with the check
// only for `Cleanup Complete` that freed something (item 28: `Cleanup Stopped` and nothing freed are neutral); the freed figure at hero
// size; the before/after line; today's done lines under it (item 26); Scan Again. Every figure is the refreshed page's model's.
// Idle and Scanning draw the page's hero in the ring's place (SH2, SH9, SH10):
// one tick per place in the page's tone over a glow before a scan, neutral ticks with a lit stretch turning over them during one
// (the figures under the title say how far it is), every tick lit once it has finished, and the title one step larger.

enum LookSmartCleanHub {
    static let spoken = "Smart Clean"
    static let freedWord = "freed"
    /// The read-only line (V25): the places a scan checks, and that it removes nothing.
    static var readOnly: String { "\(SmartCleanPlaces.placeCount) places · read-only scan, nothing is removed" }
    /// Start Scan's reason while a pressed scan waits for the scan or clean under way (item 25).
    static let waitingReason = "The scan starts when the current scan or clean ends."
    /// The mock's before/after bar: at most 300 pt; a done line at most 420.
    static let freeSpaceWidth: CGFloat = 300
    static let lineWidth: CGFloat = 420
    /// The placeholder's least width (mock `.phb`).
    static let placeholderWidth: CGFloat = 320

    /// The ring with the broom, or Done's check, above `content`, centred in the column; scrolls when the column is too short.
    struct Frame<Content: View>: View {
        let phase: LookRingHub<BroomGlyph>.Phase
        /// VoiceOver's value for the ring in place of the phase's own words (`LookRingHub.value`).
        var value: String?
        /// The page's hero in place of the ring (Idle and Scanning), and whether its glow is lit.
        var hero: ScanHero?
        var lit = false
        @ViewBuilder let content: Content

        var body: some View {
            GeometryReader { proxy in
                ScrollView(.vertical) {
                    VStack(spacing: Theme.Space.s3) {
                        LookRingHub(phase: phase, spoken: LookSmartCleanHub.spoken, value: value, hero: hero, lit: lit) {
                            // The hero's broom is sized to the ring, as a symbol inside it is (mock `broom(34)`).
                            hero != nil
                                ? BroomGlyph(fitted: LookScanHeroLayout.side * LookRingHub<BroomGlyph>.markShare, weight: TypeScale.weight(.title))
                                : BroomGlyph(text: .total, weight: TypeScale.weight(.title))
                        }
                        .padding(.bottom, Theme.Space.s1)
                        content
                    }
                    .multilineTextAlignment(.center)
                    .padding(.vertical, Theme.Space.s6)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                }
                .scrollIndicators(.never)
            }
        }
    }

    // MARK: Idle

    struct Idle: View {
        let waiting: Bool
        var blockedReason: String?
        /// On a folder (a stopped first scan): the folder's words, no count of places (folder-scope FS9).
        var folder = false
        /// The first scan after the Welcome page's permission step was skipped (R7):
        /// `Scan Without It` and `Allow Full Disk Access` in Start Scan's place; nil draws Start Scan.
        var asksAccess: ScanAccessAsk?
        let scan: () -> Void
        /// Start Scan is under the pointer: the hero's glow brightens (SH6).
        @State private var hovering = false

        var body: some View {
            let reason = waiting ? LookSmartCleanHub.waitingReason : blockedReason
            let title = waiting ? SmartCleanPlaces.waitingTitle : folder ? FolderScopeCopy.idleTitle : SmartCleanPlaces.idleTitle
            // A folder's scan has no places to draw (folder-scope FS9): its hub keeps the plain ring.
            let hero = folder ? nil : ScanHero.smartCleanIdle()
            Frame(phase: .idle, hero: hero, lit: hovering && reason == nil) {
                Text(title).font(.scaled(LookScanHeroLayout.titleStep, .title)).lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Text(folder ? FolderScopeCopy.smartCleanOption : SmartCleanRefreshIdleView.line).font(.scaled(.base))
                    .foregroundStyle(Theme.Look.ink3).lineLimit(2)
                Group {
                    if let asksAccess {
                        ScanAccessAskButtons(ask: asksAccess, blockedReason: reason)
                    } else {
                        LookButtonFace(filled: true, lively: true, enabled: reason == nil, height: LookButtonFace<EmptyView>.forwardHeight,
                                       font: .heading) {
                            HStack(spacing: Theme.Space.s2) {
                                Image(systemName: "magnifyingglass").font(.icon(.small, .value))
                                Text(SmartCleanRefreshIdleView.start)
                            }
                            .lineLimit(1)
                        }
                        .modifier(LookActivation<Int>(enabled: reason == nil, cornerRadius: Theme.Radius.controlFace, offIsButton: true,
                                                      filledFace: true, action: scan))
                        .help(reason ?? "")
                        .accessibilityElement(children: .ignore).accessibilityLabel(SmartCleanRefreshIdleView.start).accessibilityHint(reason ?? "")
                        .onHover { hovering = $0 }
                    }
                }
                .padding(.top, Theme.Space.s1)
                HStack(spacing: Theme.Space.s1) {
                    Image(systemName: "checkmark.shield").font(.icon(.small)).accessibilityHidden(true)
                    Text(folder ? FolderScopeCopy.readOnly : LookSmartCleanHub.readOnly)
                }
                .font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
            }
        }
    }

    // MARK: Scanning

    struct Scanning: View {
        let tracker: () -> SmartCleanScanTracker
        let startedAt: Date
        var finished = false
        /// On a folder: `Scanning for build output`, Found and Elapsed only (folder-scope FS9).
        var folder = false
        let stop: () -> Void
        @Environment(\.windowVisible) private var windowVisible
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.playsEntryMotion) private var playsEntryMotion

        var body: some View {
            // Read here, so a progress tick redraws the hub and not the page.
            let tracked = tracker()
            let figures = SmartCleanScanFigures(tracker: tracked, startedAt: startedAt, now: startedAt)
            let easing = playsEntryMotion && !reduceMotion && windowVisible ? Theme.Motion.base : nil
            // The hero's ticks are the tracker's total, where they are; the turn says a scan runs and the figures say how far. A folder's
            // scan names no places (folder-scope FS9): the plain ring.
            let hero = folder ? nil : ScanHero.smartCleanScanning(tracked, finished: finished)
            Frame(phase: .scanning(finished ? 1 : figures.fraction), hero: hero) {
                Text(folder ? FolderScopeCopy.scanningTitle : SmartCleanRefreshScanningView.title).font(.scaled(LookScanHeroLayout.titleStep, .title))
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                HStack(alignment: .top, spacing: Theme.Space.s6) {
                    figure("Found") { SmartCleanEasedBytes(bytes: Double(figures.foundBytes)).animation(easing, value: figures.foundBytes) }
                    if !folder {
                        figure("Places checked") { Text("\(finished ? figures.places : figures.placesChecked) of \(figures.places)") }
                    }
                    figure("Elapsed") {
                        TimelineView(SmartCleanElapsedSchedule(start: startedAt, running: windowVisible && !finished)) { context in
                            Text(SmartCleanScanFigures.elapsedText(Int(context.date.timeIntervalSince(startedAt).rounded(.down))))
                        }
                    }
                }
                LookButton(title: SmartCleanRefreshScanningView.stop, height: LookToolbarLayout.control, action: stop).disabled(finished)
                Text(SmartCleanRefreshScanningView.placeholderTitle).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
                    .padding(.vertical, Theme.Space.s3).padding(.horizontal, Theme.Space.s6)
                    .frame(minWidth: LookSmartCleanHub.placeholderWidth)
                    .lookSurface(.control(.flat), in: RoundedRectangle(cornerRadius: Theme.Radius.group))
                    .padding(.top, Theme.Space.s1)
            }
        }

        private func figure<Value: View>(_ label: String, @ViewBuilder value: () -> Value) -> some View {
            VStack(spacing: 0) {
                value().font(.scaled(.subfigure, .title)).numerals().lineLimit(1)
                Text(label).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
            }
            .fixedSize()
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Cleaning

    struct Cleaning: View {
        let plan: SmartCleanRefreshRunPlan?
        let meter: () -> CleanRunMeter?
        /// The run waits behind macOS's password dialog: the line under the figure says so instead of a count that does not move.
        var waitingForAuthentication = false
        @Environment(\.windowVisible) private var windowVisible

        var body: some View {
            // Paused while no one can see the window; the next tick catches up with the meter (today's cleaning view's pace).
            TimelineView(LookSmartCleanRunSchedule(running: windowVisible)) { context in
                let run = plan.flatMap { plan in meter().map { SmartCleanRefreshRun(meter: $0, plan: plan, at: context.date) } }
                let processed = CleanFigure(bytes: run?.processedBytes ?? 0)
                Frame(phase: .cleaning(run?.level ?? 0)) {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                        LookSmartCleanFigure(figure: processed, step: .hero)
                        Text(run?.ofTotal ?? "").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).numerals()
                    }
                    .lineLimit(1)
                    .accessibilityElement(children: .combine)
                    Text(SmartCleanRefreshRun.caption(run, waitingForAuthentication: waitingForAuthentication))
                        .font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).monospacedDigit()
                        .lineLimit(1)
                }
            }
        }
    }

    // MARK: Done

    struct Done: View {
        let done: SmartCleanRefreshDone
        let freeSpace: LookSmartCleanFreeSpace?
        var scanBlockedReason: String?
        let scan: () -> Void
        let emptyTrash: () -> Void
        let perform: (CleanFailureGroup.Action) -> Void
        /// On a folder: the way back beside Scan Again, `Back to Storage Explorer` when the scan began there, else `Whole Home` (FS9, FS14).
        var folder: SmartCleanFolderView?
        /// Causes whose command was copied: their action now reads Scan again (as today's `CleanRunFindings`).
        @State private var copied: Set<String> = []

        var body: some View {
            // A stopped run keeps the quiet check whatever it freed; the ring then says `Cleanup Stopped`, never the phase's own
            // "Done, nothing freed" beside a figure that says otherwise.
            Frame(phase: .done(freed: !done.stopped && done.freedBytes > 0), value: done.stopped ? done.title : nil) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                    LookSmartCleanFigure(figure: CleanFigure(bytes: done.freedBytes, mark: done.freedMark), step: .hero)
                    Text(LookSmartCleanHub.freedWord).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
                }
                .lineLimit(1)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(done.title), \(done.freedSpoken) \(LookSmartCleanHub.freedWord)")
                if let freeSpace { LookSmartCleanFreeSpaceLine(freeSpace: freeSpace).frame(width: LookSmartCleanHub.freeSpaceWidth) }
                ForEach(done.lines) { line in
                    LookSmartCleanNoteLine(text: line.text, warning: line.warning, action: title(of: line),
                                           blockedReason: line.action == .emptyTrash ? scanBlockedReason : nil) { act(line) }
                        .frame(maxWidth: LookSmartCleanHub.lineWidth)
                }
                HStack(spacing: Theme.Space.s2) {
                    if let folder {
                        if folder.fromStorage {
                            LookButton(title: FolderScopeCopy.backToStorage, leading: AppState.Screen.storage.icon, height: LookToolbarLayout.control,
                                       action: folder.backToStorage)
                        } else {
                            LookButton(title: FolderScopeCopy.wholeHome, leading: "house", height: LookToolbarLayout.control, action: folder.clear)
                        }
                    }
                    LookButton(title: LookSmartCleanPage<EmptyView>.scanAgain, leading: "arrow.clockwise", height: LookToolbarLayout.control, action: scan)
                        .disabled(scanBlockedReason != nil).help(scanBlockedReason ?? "")
                }
                .fixedSize()
                .padding(.top, Theme.Space.s1)
                // Asked only when something was freed and no line here warns. An app's hold shows on its table row and does not count.
                if !done.stopped, done.freedBytes > 0, !done.lines.contains(where: \.warning) {
                    GitHubStarInvite(model: .shared)
                }
            }
        }

        private func title(of line: SmartCleanRefreshDoneLine) -> String? {
            guard let action = line.action else { return nil }
            return copied.contains(line.id) ? CleanFailureGroup.Action.scanAgain.title : action.title
        }

        private func act(_ line: SmartCleanRefreshDoneLine) {
            if copied.contains(line.id) {
                copied.remove(line.id)
                scan()
                return
            }
            switch line.action {
            case .emptyTrash?: emptyTrash()
            case .cause(let action)?:
                if case .copyCommand = action { copied.insert(line.id) }
                perform(action)
            case nil: break
            }
        }
    }
}

extension LookSmartCleanHub {
    /// A folder with no build output (folder-scope FS9, mock `sc-empty`): the quiet check, `No build output here`, Scan Again, and the
    /// other tool on the same folder.
    struct FolderEmpty: View {
        var scanBlockedReason: String?
        let scan: () -> Void
        let findLargeFiles: () -> Void
        var findLargeFilesBlocked: String?

        var body: some View {
            Frame(phase: .done(freed: false), value: FolderScopeCopy.emptyTitle) {
                Text(FolderScopeCopy.emptyTitle).font(.scaled(.heading, .title)).lineLimit(1).accessibilityAddTraits(.isHeader)
                HStack(spacing: Theme.Space.s2) {
                    LookButton(title: LookSmartCleanPage<EmptyView>.scanAgain, leading: "arrow.clockwise", height: LookToolbarLayout.control,
                               action: scan)
                        .disabled(scanBlockedReason != nil).help(scanBlockedReason ?? "")
                    LookButton(title: FolderScopeCopy.findLargeFilesHere, leading: AppState.Screen.largeFiles.icon, height: LookToolbarLayout.control,
                               action: findLargeFiles)
                        .disabled(findLargeFilesBlocked != nil).help(findLargeFilesBlocked ?? "")
                }
                .fixedSize()
                .padding(.top, Theme.Space.s1)
            }
        }
    }
}

/// When the run's hub and card read the meter's paced level: every 0.25 s while someone can see the window (today's cleaning view's
/// pace), once otherwise. Not a frame loop: the ring's arc eases between readings on its own animation (`LookProgressRing`).
struct LookSmartCleanRunSchedule: TimelineSchedule {
    let running: Bool
    static let interval: TimeInterval = 0.25

    func entries(from startDate: Date, mode: TimelineScheduleMode) -> AnyIterator<Date> {
        var next: Date? = startDate
        let running = running
        return AnyIterator {
            guard let now = next else { return nil }
            next = running ? now.addingTimeInterval(Self.interval) : nil
            return now
        }
    }
}

/// A byte figure at a key size with its unit smaller and quieter (mock `.fg small`): `3.26` in `step`, `GB` in its unit step, a ceiling's words before it and a floor's `+` after the unit in the quiet ink.
struct LookSmartCleanFigure: View {
    let figure: CleanFigure
    let step: TypeScale.Step

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
            if !figure.lead.isEmpty { Text(figure.lead).font(.scaled(step.unit)).foregroundStyle(Theme.Look.ink3) }
            Text(figure.value).font(.scaled(step, .title)).numerals()
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                Text(figure.unit).font(.scaled(step.unit))
                // A floor's `+` is one step above the unit, as the approved mock draws it.
                if !figure.trail.isEmpty { Text(figure.trail).font(.scaled(step.unit.plus)) }
            }
            .foregroundStyle(Theme.Look.ink3)
        }
        .lineLimit(1).fixedSize()
        .accessibilityElement(children: .ignore).accessibilityLabel(figure.spoken)
    }
}

/// Done's before/after (mock `.ba`): the disk as used now, the part its free space rose by, and the free space before, then
/// `Free now 251 GB · was 248 GB`. The bar shows only with the disk's capacity.
struct LookSmartCleanFreeSpaceLine: View {
    let freeSpace: LookSmartCleanFreeSpace

    var body: some View {
        VStack(spacing: Theme.Space.s1) {
            if let parts = freeSpace.parts {
                let whole = Double(max(1, parts.reduce(Int64(0)) { $0 + max(0, $1.bytes) }))
                let tones = [Theme.Look.idle, Theme.Look.action, Theme.Look.track]
                LookStackedBar(segments: zip(parts, tones).map { part, tone in
                    LookStackedBar.Segment(name: part.name, value: CleanCopy.bytes(UInt64(max(0, part.bytes))), share: Double(max(0, part.bytes)) / whole,
                                           color: tone)
                }, swatch: .dot, gap: LookSteppedBar.gap, minimum: 0)
                .frame(height: Theme.LookSize.rowBar)
            }
            Text(freeSpace.line).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).monospacedDigit().lineLimit(1).truncationMode(.tail)
                .help(freeSpace.line)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(freeSpace.line)
    }
}

/// One line under the hub or the table (mock `.note`): an info or warning mark, the sentence, and its one action as a quiet button.
struct LookSmartCleanNoteLine: View {
    let text: String
    var warning = false
    var action: String?
    /// Why the action cannot run now: it is dimmed and says why.
    var blockedReason: String?
    var run: () -> Void = {}
    /// UR-M3: the held line's Quit, before the action.
    var quit: SmartCleanHeldQuitButton?

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            if warning {
                LookStateIcon(severity: .warning)
            } else {
                Image(systemName: "info.circle").font(.icon(.small)).foregroundStyle(Theme.Look.ink3).accessibilityHidden(true)
            }
            Text(text).font(.scaled(.caption)).foregroundStyle(warning ? Theme.Look.chipInk : Theme.Look.ink2).multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            if let quit { quit }
            if let action {
                LookButton(title: action, action: run).fixedSize().disabled(blockedReason != nil).help(blockedReason ?? "")
            }
        }
        .accessibilityElement(children: .contain)
    }
}
