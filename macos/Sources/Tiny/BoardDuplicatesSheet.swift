import Foundation
import TinyEngine

// What the board's Duplicates sheet says (spec 2026-12-13-widget-board, track B; D90 to D95, D104 to D113; render "TinySift — Duplicates
// Sheet"), from `DuplicatesState` and its own words. Logic only: every figure is the state's, every sentence `DuplicatesCopy`'s. The sheet
// moves copies only through `DuplicatesState.requestMove`, and shares their space only through `requestShare`.
//
// Public API
//   BoardDuplicatesSheet.make(page:folder:now:saved:held:)   the header's caption, the card, the chips and the footer
//   BoardDuplicatesSheet.Result                              the result line: the move with Stop, its sentence with Undo and Empty Trash
//   BoardDuplicatesSheet.Result.share(_:)                    Share Space's own line: the run with Stop, then what it did with Done
//   BoardDuplicatesSheet.Message                             the body of a sheet with no list
//   BoardDuplicatesSheet.Open                                an open group: its facts and one line per copy

@MainActor struct BoardDuplicatesSheet {
    static let title = AppState.Screen.duplicates.title

    /// `Home folder · scanned 2 days ago`: the scope and the age, never the figure (D106).
    let caption: String
    /// The card: a ceiling's words, the number with its unit, the selection's legend and share of the bar.
    let figureLead: String
    let figure: String
    let legend: String
    let share: Double
    let chips: [BoardToolChip]
    /// The footer: the selection's words (no size), the button's name with its size, and why it waits.
    let footerWords: String
    let moveTitle: String
    let moveHelp: String
    let moveHeld: String?
    /// The sheet draws `Move to Trash | Share Space` under the header (`ShareSpaceSwitch`), and what Share Space does while it is picked.
    let offersShare: Bool
    let shareLine: String?

    static let counts = "in extra copies"
    static let nothingSelected = "Nothing selected"
    static let waitForOperation = "Wait for the current task to finish."

    /// Why a tick is locked: a running scan says so; a keeper check, a move or an Undo waits for the current operation.
    @MainActor static func lockedReason(_ page: DuplicatesState) -> String {
        page.isScanning ? CleanReviewPanelModel.lockedReason : waitForOperation
    }
    static let review = "Review what moves before anything does"
    /// Over the radio column of an open group, since the group's sentence names the mark.
    static let keepColumn = "Keep"
    static let reveal = "Show in Finder"
    static let quickLook = "Quick Look"
    /// An open group lists ten copies before `Show N more` (D108).
    static let copyLimit = 10
    /// The result line names three groups whose copies stayed, then counts the rest, as the page does.
    static let skippedLimit = 3
    /// Share Space's line also says when space comes back and what a Stop left, before the files it names.
    static let shareLimit = 5

    /// The list is what the sheet draws: a scan's groups, under review, confirming, moving or after a move.
    static func lists(_ page: DuplicatesState) -> Bool {
        switch page.phase {
        case .results, .confirming, .moving, .sharing, .done: !page.groups.isEmpty
        case .scanning: page.keepsList
        case .notScanned, .empty, .failed: false
        }
    }

    /// `scope` is the folder's display name on a folder scan; nil on the whole home. `saved` is the whole home's last finished scan kept
    /// across launches (the tile's own): it dates a sheet not scanned this session. `held` names the write a move waits for, if one runs.
    static func make(page: DuplicatesState, folder: String?, now: Date, saved: CleanLastScan? = nil, held: String? = nil) -> BoardDuplicatesSheet {
        let found = page.foundFigure
        let parts = found.parts
        let ticked = page.tickedGroups
        let selected = page.tickedFigure
        let whole = page.groups.reduce(UInt64(0)) { $0 &+ ($1.isTicked ? $1.frees : $1.extra) }
        let moving = page.phase == .moving
        let shares = page.action == .shareSpace
        let running = moving || page.phase == .sharing
        var waiting: String?
        if page.keepsList {
            waiting = CleanCopy.waitForScan
        } else if !page.isWorking, !running, page.phase != .confirming {
            if let scan = page.scanElsewhere() {
                waiting = ActionCopy.waitsForScan(scan)
            } else if page.writeBlocked {
                waiting = held ?? waitForOperation
            }
        }
        let words: String
        // A hold comes before the selection: the header's Scan Again waits on it too and says why only here (D152).
        if let waiting {
            words = waiting
        } else if shares {
            // The approved mock's footer: Share Space is a ceiling, so its size stands beside its count.
            words = ticked.isEmpty ? DuplicatesShareCopy.nothingSelected : DuplicatesShareCopy.footer(selected.bytes, groups: ticked.count)
        } else if !ticked.isEmpty {
            words = "\(DuplicatesCopy.count(ticked.count)) of \(DuplicatesCopy.count(page.groups.count)) selected"
        } else {
            words = DuplicatesCopy.heroLine(ticked: 0, groups: page.groups.count, extra: found.text, left: page.phase == .done || page.lastRun != nil)
        }
        let scope = folder ?? LookLargeFilesHubModel.homeScope
        let title: String, help: String
        if let run = page.sharing {
            title = DuplicatesShareCopy.sharingButton(run)
            help = DuplicatesShareCopy.sharingStatus
        } else if shares {
            title = DuplicatesShareCopy.button
            help = waiting ?? (ticked.isEmpty ? DuplicatesShareCopy.help : DuplicatesShareCopy.review)
        } else {
            title = moving ? DuplicatesCopy.movingButton(page.moved.done, of: page.moved.total) : page.moveLabel
            help = moving ? DuplicatesCopy.movingStatus : waiting ?? (ticked.isEmpty ? DuplicatesCopy.moveHelp : review)
        }
        return BoardDuplicatesSheet(
            caption: [scope, age(page, now: now, saved: folder == nil ? saved : nil)].joined(separator: " · "),
            figureLead: parts.lead, figure: parts.number + "\u{00A0}" + parts.unit + parts.trail,
            legend: ticked.isEmpty ? nothingSelected : "\(selected.text) selected",
            share: whole == 0 || ticked.isEmpty ? 0 : min(Double(selected.bytes) / Double(whole), 1),
            chips: chips(page), footerWords: words,
            moveTitle: title, moveHelp: help, moveHeld: waiting,
            offersShare: ShareSpaceSwitch.isOn && lists(page), shareLine: shares ? DuplicatesShareCopy.line : nil)
    }

    /// `scanned 2 days ago`, or what the state says before a list: the page's own status words in lower case.
    static func age(_ page: DuplicatesState, now: Date, saved: CleanLastScan? = nil) -> String {
        switch page.phase {
        case .notScanned: saved.map { "scanned \(CleanLastScan.age(of: $0.finishedAt, at: now))" } ?? "not scanned yet"
        case .scanning where !page.keepsList: "scanning…"
        case .sharing: DuplicatesShareCopy.sharingAge
        case .failed(let message): message == DuplicatesCopy.busyMessage ? "another operation is running" : "scan failed"
        case .scanning, .empty, .results, .confirming, .moving, .done:
            page.scannedAt.map { "scanned \(CleanLastScan.age(of: $0, at: now))" } ?? "scanned"
        }
    }

    /// D93, D105: `All` with no count, then the kinds that have groups (a selected kind stays so the way back shows). A kind the filter
    /// hides says how many of its groups are selected (D111).
    static func chips(_ page: DuplicatesState) -> [BoardToolChip] {
        var chips = [BoardToolChip(id: "all", title: "All", selected: page.kind == nil, spoken: "All kinds")]
        for kind in DuplicatesKind.allCases {
            let count = page.count(of: kind)
            guard count > 0 || page.kind == kind else { continue }
            let hidden = page.hiddenTicked(kind)
            let note = hidden > 0 ? "· \(DuplicatesCopy.count(hidden)) selected" : nil
            chips.append(BoardToolChip(id: kind.rawValue, title: kind.chip, count: count, note: note, selected: page.kind == kind,
                                       spoken: [kind.chip, "\(count)", hidden > 0 ? "\(hidden) selected" : nil].compactMap { $0 }.joined(separator: ", ")))
        }
        return chips
    }

    /// The card read as one sentence for VoiceOver.
    var spoken: String { "\(figureLead) \(figure) \(Self.counts), \(legend)".trimmingCharacters(in: .whitespaces) }

    // MARK: A group's row

    struct Row: Equatable {
        /// `Keeps ~/Movies/Exports`: the part of the caption that gives way, in the middle.
        let keeps: String
        /// ` · oldest copy`: never cut.
        let reason: String
        let files: String
        let size: String
        let selected: Bool
        /// Why this group's copies stayed in the last move; nil otherwise.
        let warning: String?
    }

    static func row(_ group: DuplicatesGroup, page: DuplicatesState, home: String = NSHomeDirectory()) -> Row {
        let skipped = page.stayedLine(group.id)
        // Share Space keeps every file, so the row says where they are instead of which one stays.
        let shares = page.action == .shareSpace
        return Row(keeps: shares ? DuplicatesShareCopy.places(group.members.map(\.path), home: home)
                       : DuplicatesCopy.keeps(DuplicatesPaths.folder(group.keeperMember?.path ?? "", home: home)),
                   reason: shares ? "" : " · \(group.reason)",
                   files: DuplicatesCopy.files(group.members.count),
                   size: LargeFilesFigure(bytes: group.isTicked ? group.frees : group.extra, isExact: group.isExact).text,
                   selected: group.isTicked, warning: skipped)
    }

    // MARK: An open group

    /// One copy as an open group draws it.
    struct Copy: Identifiable, Equatable {
        /// The member's ID, which the tick and the Keep radio hand the state.
        let id: String
        let path: String
        /// The path with the group's shared folder dropped.
        let shown: String
        /// Every path a tick of this copy moves, for the tooltip.
        let help: String
        /// The date, then what is particular to this copy: a clone, a lock, its other links, a keeper that changed.
        let caption: String
        let isKeeper: Bool
        let ticked: Bool
        let tickable: Bool
        /// `stays` for the keeper, what the copy frees otherwise; nil for the second and later clones of a family, whose figure shows once.
        let figure: String?
        /// Why the tick is off; nil while it can be pressed.
        let locked: String?
    }

    struct Open: Equatable {
        /// `12 files · 2.4 GB each`, only when the copy lines are cut; the shared folder, only when there is one. Nil otherwise.
        let subtitle: String?
        let facts: [String]
        let copies: [Copy]
        /// `Show 4 more · 9.6 GB`; nil when every copy shows.
        let more: String?
    }

    static func open(_ group: DuplicatesGroup, page: DuplicatesState, expanded: Bool, home: String = NSHomeDirectory()) -> Open {
        let shared = DuplicatesPaths.shared(group.members.map(\.path), home: home)
        var shown = group.members
        if !expanded, shown.count > copyLimit {
            shown = Array(shown.prefix(copyLimit))
            // The copy that stays is always among the lines shown.
            if !shown.contains(where: { $0.id == group.keeper }), let keeper = group.keeperMember { shown[copyLimit - 1] = keeper }
        }
        let shownIDs = Set(shown.map(\.id))
        let hidden = group.members.filter { !shownIDs.contains($0.id) }
        let firstOfFamily = group.members.first { group.figures.together.contains($0.id) }?.id
        func frees(_ id: String) -> UInt64 {
            if group.figures.together.contains(id) { return id == firstOfFamily ? group.figures.togetherFrees : 0 }
            return group.figures.alone(id)
        }
        let each = LargeFilesFigure(bytes: group.bytes, isExact: true).text
        var subtitle: String?
        if !hidden.isEmpty {
            subtitle = DuplicatesCopy.modalSubtitle(files: group.members.count, each: each, under: shared)
        } else if let shared {
            subtitle = "\(DuplicatesCopy.files(group.members.count)) · all under \(shared)"
        }
        let shares = page.action == .shareSpace
        var facts = [DuplicatesCopy.keepFact(group.reason), shares ? DuplicatesShareCopy.fact : DuplicatesCopy.keepFact]
        if !group.figures.together.isEmpty {
            facts.append(DuplicatesCopy.cloneFact(outside: true, count: group.figures.together.count))
        } else if group.members.contains(where: { $0.id != group.keeper && group.figures.copies[$0.id]?.lock == .sharesBlocksWithKept }) {
            facts.append(shares ? DuplicatesShareCopy.cloneFact : DuplicatesCopy.cloneFact(outside: false, count: 1))
        }
        let keeperChanged = page.skippedNow.contains { $0.groupID == group.id && $0.reason == .keeperChanged }
        let copies = shown.map { member -> Copy in
            let isKeeper = member.id == group.keeper
            let tickable = group.figures.tickable(member.id)
            var note: String?
            if isKeeper {
                note = keeperChanged ? DuplicatesCopy.keeperChanged : nil
            } else if group.figures.together.contains(member.id) {
                note = DuplicatesCopy.cloneTogether
            } else if let lock = group.figures.copies[member.id]?.lock {
                note = lock == .sharesBlocksWithKept ? DuplicatesCopy.cloneLocked : DuplicatesCopy.sharesOutside
            }
            let links = member.otherLinks.isEmpty ? nil : DuplicatesCopy.links(member.otherLinks.count)
            var figure: String?
            if isKeeper {
                figure = DuplicatesCopy.staysTrailing
            } else if !group.figures.together.contains(member.id) || member.id == firstOfFamily {
                figure = LargeFilesFigure(bytes: frees(member.id), isExact: group.isExact).text
            }
            return Copy(id: member.id, path: member.path, shown: DuplicatesPaths.within(member.path, shared: shared, home: home),
                        help: ([member.path] + member.otherLinks).map { DuplicatesPaths.display($0, home: home) }.joined(separator: "\n"),
                        caption: [DuplicatesCopy.created(member.created), note, links].compactMap { $0 }.joined(separator: " · "),
                        isKeeper: isKeeper, ticked: group.picked.contains(member.id), tickable: tickable, figure: figure,
                        locked: isKeeper || tickable ? nil : note)
        }
        var more: String?
        if !hidden.isEmpty {
            let bytes = hidden.reduce(UInt64(0)) { $0 &+ frees($1.id) }
            more = DuplicatesCopy.showMore(hidden.count) + (bytes > 0 ? " · \(LargeFilesFigure(bytes: bytes, isExact: group.isExact).text)" : "")
        }
        return Open(subtitle: subtitle, facts: facts, copies: copies, more: more)
    }

    // MARK: No list

    /// The body while there is no list: never scanned (what it looks at, read-only, with Find Duplicates: D94), a scan's stage and its
    /// three counts, busy, failed, nothing found. A scan stopped goes back to what stood before it, as on the page.
    struct Message: Equatable {
        enum Button: Equatable { case find, scanAgain }

        let title: String
        var sentences: [String] = []
        var counts: [BoardToolCount] = []
        var button: Button?
    }

    static func message(_ page: DuplicatesState, folder: String?) -> Message {
        switch page.phase {
        case .notScanned:
            return Message(title: DuplicatesCopy.findTitle, sentences: [folder == nil ? DuplicatesCopy.findLine : DuplicatesCopy.folderLine, DuplicatesCopy.neverLine],
                           button: .find)
        case .scanning:
            let progress = page.progress
            return Message(title: DuplicatesCopy.stageTitle(progress.stage), counts: [
                BoardToolCount(label: DuplicatesCopy.checked, value: DuplicatesCopy.count(progress.checked)),
                BoardToolCount(label: DuplicatesCopy.candidates, value: DuplicatesCopy.count(progress.candidates), shown: progress.stage != .listing),
                BoardToolCount(label: DuplicatesCopy.read, value: DuplicatesCopy.read(progress.read, of: max(progress.toRead, 1)), shown: progress.stage == .reading),
            ])
        case .failed(let message):
            let busy = message == DuplicatesCopy.busyMessage
            return Message(title: busy ? DuplicatesCopy.busyTitle : DuplicatesCopy.failedTitle, sentences: [busy ? DuplicatesCopy.busyLine : message],
                           button: .scanAgain)
        case .empty where page.lastRun == nil && page.foundGroups == 0:
            let blocked = !page.unreadableFolders.isEmpty || !page.unreadFiles.isEmpty
            return Message(title: blocked ? DuplicatesCopy.emptyBlockedTitle : DuplicatesCopy.emptyTitle,
                           sentences: [DuplicatesCopy.emptyLine(checked: page.filesChecked, folder: page.root, unreadFolders: page.unreadableFolders.count,
                                                                unreadFiles: page.unreadFiles.count, shared: page.sharedGroups)],
                           button: .scanAgain)
        case .empty, .results, .confirming, .moving, .sharing, .done:
            // Every group the scan listed has been moved (the line may be gone after Empty Trash): this only says nothing is left.
            return Message(title: DuplicatesCopy.emptyTitle, button: .scanAgain)
        }
    }

    /// The line over a list whose scan could not read everything; nil when it read it all.
    static func unread(_ page: DuplicatesState) -> String? {
        guard lists(page), !page.unreadableFolders.isEmpty || !page.unreadFiles.isEmpty else { return nil }
        var cant: [String] = []
        let folders = page.unreadableFolders.count, files = page.unreadFiles.count
        if folders > 0 { cant.append("\(DuplicatesCopy.count(folders)) \(folders == 1 ? "folder" : "folders") could not be read") }
        if files > 0 { cant.append("\(DuplicatesCopy.count(files)) \(files == 1 ? "file" : "files") could not be read to the end") }
        return "\(DuplicatesCopy.unreadPill). \(cant.joined(separator: ", and "))."
    }

    // MARK: The result line

    /// The result line (D92, D95, D104, D110): the move with Stop while it runs, then what the page's notice says with Undo and Empty
    /// Trash, the groups that stayed under it with their reasons; a refusal with no move is a warning line. A × only without Undo.
    struct Result: Equatable {
        enum Action: Equatable { case stop(enabled: Bool), undo(enabled: Bool), emptyTrash(enabled: Bool), openAutomation, done }

        let mark: BoardToolMark
        let title: String
        var detail: String?
        let actions: [Action]
        let dismissable: Bool

        /// Share Space's own line, over an earlier move's line, whose Undo stands: the run with Stop, then what it did with Done.
        @MainActor static func share(_ page: DuplicatesState) -> Result? {
            if page.isScanning { return nil }
            if let run = page.sharing {
                return Result(mark: .running, title: DuplicatesShareCopy.sharing(run), actions: [.stop(enabled: !page.stopping)], dismissable: false)
            }
            guard let result = page.shareResult else { return nil }
            let limit = BoardDuplicatesSheet.shareLimit
            let lines = result.lines.count > limit ? Array(result.lines.prefix(limit)) + [DuplicatesCopy.andMore(result.lines.count - limit)] : result.lines
            return Result(mark: result.warns ? .warning : .symbol("checkmark"), title: result.title,
                          detail: lines.isEmpty ? nil : lines.joined(separator: "\n"), actions: [.done], dismissable: false)
        }

        @MainActor static func of(_ page: DuplicatesState, finder: PermissionObservation) -> Result? {
            // A new scan ends the last move's line; Stop brings both back.
            if page.isScanning { return nil }
            if page.phase == .moving {
                return Result(mark: .running, title: movingLine(page), actions: [.stop(enabled: !page.stopping)], dismissable: false)
            }
            // Share Space has a line of its own; an earlier move's stays under it.
            if page.holdsActionGuard, page.phase != .sharing {
                return Result(mark: .running, title: BoardRun.puttingBack.caption, actions: [], dismissable: false)
            }
            let run = page.lastRun
            let settled = page.phase != .confirming
            let blocked = if case .blocked = finder { true } else { false }
            let granted = if case .observed = finder { true } else { false }
            let refused = page.emptyTrashRefused && !granted
            let moved = (run?.movedCopies ?? 0) > 0
            var actions: [Action] = []
            if run?.moveID != nil { actions.append(.undo(enabled: page.canUndo && settled)) }
            if moved {
                actions.append(blocked || refused ? .openAutomation
                               : .emptyTrash(enabled: settled && !page.isWorking && !page.writeBlocked && page.scanElsewhere() == nil))
            }
            var lines = problemLines(page.problem)
            if moved, blocked, !refused { lines.append(PermissionCopy.finderTurnedOff) }
            // Scan Again stays on while Undo stands, as on Browsers, so the line says what it costs (detail review 2026-12-19). It is a
            // note, not a problem: it never turns the line's mark into a warning.
            let undoNote = run?.moveID != nil && page.canUndo ? [BoardBrowsersSheet.scanEndsUndo] : []
            let dismissable = !actions.contains { if case .undo = $0 { true } else { false } }
            func line(_ mark: BoardToolMark, _ title: String, _ details: [String]) -> Result {
                let details = details + undoNote
                return Result(mark: mark, title: title, detail: details.isEmpty ? nil : details.joined(separator: "\n"), actions: actions,
                              dismissable: dismissable)
            }
            let movedLine = run.map { DuplicatesCopy.moved(figure: $0.freed.text, copies: $0.movedCopies, groups: $0.movedGroups) }
            if refused, moved { return line(.warning, PermissionCopy.trashNotEmptied, lines) }
            if let notice = page.notice {
                // A later move that took nothing leaves the earlier move's line and Undo standing (D110).
                if notice == DuplicatesCopy.nothingMoved, moved, let movedLine { return line(.warning, movedLine, [notice] + lines) }
                let warns = !lines.isEmpty || run?.stopped == true || !page.skippedNow.isEmpty
                return line(warns ? .warning : run != nil ? .symbol("trash") : .symbol("info.circle"), notice, lines)
            }
            if moved, let movedLine { return line(lines.isEmpty ? .symbol("trash") : .warning, movedLine, lines) }
            guard let first = lines.first else { return nil }
            return line(.warning, first, Array(lines.dropFirst()))
        }

        @MainActor static func problemLines(_ problem: String?) -> [String] {
            guard let problem else { return [] }
            let lines = problem.components(separatedBy: "\n")
            let limit = BoardDuplicatesSheet.skippedLimit
            guard lines.count > limit else { return lines }
            return Array(lines.prefix(limit)) + [DuplicatesCopy.andMore(lines.count - limit)]
        }

        /// `Moving 2 of 3 copies · 2.4 GB of 6.2 GB`, as the page's notice writes it.
        @MainActor static func movingLine(_ page: DuplicatesState) -> String {
            let total = page.tickedFigure
            let share = page.moved.total > 0 ? Double(page.moved.done) / Double(page.moved.total) : 0
            let freed = LargeFilesFigure(bytes: UInt64(Double(total.bytes) * share), isExact: total.isExact)
            return DuplicatesCopy.moving(page.moved.done, of: page.moved.total, freed: freed.text, of: total.text)
        }
    }
}
