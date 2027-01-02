import Foundation
import Observation
import TinyEngine

// Find space (widget-board D377): a size typed in Search, and one sheet that gathers what could go from Smart Clean, Large Files and Duplicates
// until it adds up. Logic only: `AppStateFindSpace` ties it to the tools, `BoardFindSpaceSheetView` draws it. What apps make again keeps
// Smart Clean's own ticks; a person's file is never ticked ahead, and every removal is the tool's own preview, confirmation and run.
//
// Public API
//   FindSpaceSwitch        whether Search offers it (`DevFlag.findSpace`)
//   FindSpaceItem          one card: what it is, its size, whether it is picked
//   FindSpaceList          the cards of every tool, a path two tools list once
//   FindSpaceState         the goal, the person's picks, and where the run stands
//   FindSpaceSheet         every word the sheet shows, and its bar

enum FindSpaceSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.findSpace) }
}

/// One card. Smart Clean's stand for a group and carry its ticks; the others stand for a file, or for the extra copies of one.
struct FindSpaceItem: Equatable, Identifiable {
    enum Source: Equatable {
        case group(String)
        case file(id: String)
        case copies(group: String)
    }

    /// A file's card is named by its paths, so a new scan never hands a pick to another file.
    let id: String
    let source: Source
    let name: String
    let caption: String
    /// What picking it takes; for a group partly ticked, what its ticks take.
    let bytes: UInt64
    var mark: CleanSizeMark = .exact
    /// Apps and tools make all of it again.
    var isSafe = false
    var isPicked = false
    /// Only part of a group is ticked, in Smart Clean's own sheet.
    var isPartly = false
    /// What a group partly ticked could give in all; nil where that is `bytes`.
    var available: UInt64?
    var availableMark: CleanSizeMark?
    /// The file Quick Look opens; nil for a group.
    var path: String?
    /// A group's symbol.
    var symbol = "doc"

    static func fileID(_ path: String) -> String { "file:" + path }
    static func copiesID(_ paths: [String]) -> String { "copies:" + paths.joined(separator: "\n") }
}

enum FindSpaceList {
    /// The person's files no cleanup group or duplicate already speaks for: `held` is every path Smart Clean lists.
    static func files(_ files: [FfiLargeFile], held: PathSet, duplicates: PathSet, picked: Set<String>) -> [FindSpaceItem] {
        files.filter { file in
            // Nor one whose original, or unpacked folder, another card could take in the same press.
            !file.isElsewhere && file.freesBytes > 0
                && ![file.path, file.keeperPath, file.extractedPath].compactMap({ $0 }).contains { held.touches($0) || duplicates.touches($0) }
        }.map { file in
            let id = FindSpaceItem.fileID(file.path)
            return FindSpaceItem(id: id, source: .file(id: file.id), name: file.title, caption: caption(file), bytes: file.freesBytes,
                                 mark: file.freesIsExact ? .exact : .upTo, isPicked: picked.contains(id), path: file.path)
        }
    }

    /// One card for the extra copies of a file: one always stays. A group Smart Clean lists any part of is left to it.
    static func copies(_ groups: [DuplicatesGroup], held: PathSet, picked: Set<String>) -> [FindSpaceItem] {
        groups.compactMap { group in
            let going = Set(group.tickable)
            let paths = group.members.filter { going.contains($0.id) }.map(\.path)
            guard let first = paths.first, group.extra > 0,
                  !group.members.contains(where: { ([$0.path] + $0.otherLinks).contains(where: held.touches) }) else { return nil }
            // The keeper is part of the name: another keeper is another question.
            let id = FindSpaceItem.copiesID([group.keeperMember?.path ?? ""] + paths)
            return FindSpaceItem(id: id, source: .copies(group: group.id), name: group.name,
                                 caption: paths.count == 1 ? "An extra copy, one stays" : "\(ResourceFormat.count(paths.count)) extra copies, one stays",
                                 bytes: group.extra, mark: group.figures.exact ? .exact : .upTo, isPicked: picked.contains(id), path: first)
        }
    }

    /// Every path of the groups, the copy that stays and a copy's other links too.
    static func paths(of groups: [DuplicatesGroup]) -> PathSet { PathSet(groups.flatMap(\.members).flatMap { [$0.path] + $0.otherLinks }) }

    private static func caption(_ file: FfiLargeFile) -> String {
        switch file.groupKind {
        case .copies: file.isUnpackedArchive ? "Already unpacked" : "A copy, the original stays"
        case .onlyCopy: LargeFilesGroup.onlyCopy.title
        default: file.reason.prefix(1).uppercased() + file.reason.dropFirst()
        }
    }

    /// Largest first; a tie keeps one order.
    static func ordered(_ items: [FindSpaceItem]) -> [FindSpaceItem] {
        items.sorted { $0.bytes != $1.bytes ? $0.bytes > $1.bytes : $0.id < $1.id }
    }
}

/// What a run did, as the tools' own reports say it.
struct FindSpaceResult: Equatable {
    var freed: UInt64 = 0
    var freedMark: CleanSizeMark = .exact
    /// Moved to the Trash: no free space until it is emptied.
    var trashed: UInt64 = 0
    var trashedMark: CleanSizeMark = .exact
    /// What macOS removes by itself after the run (simulator systems).
    var requested: UInt64 = 0
    /// Items Smart Clean took, those with no bytes too.
    var removed: UInt64 = 0
    var problems: [String] = []

    var didNothing: Bool { freed == 0 && trashed == 0 && requested == 0 && removed == 0 }
}

@MainActor @Observable
final class FindSpaceState {
    enum Phase: Equatable {
        case picking
        /// Previews are built, or the confirmation is open.
        case asking
        case cleaning
        case done(FindSpaceResult)
    }

    /// The tools it gathers from, in the order they scan.
    static let tools: [ScanEverythingTool] = [.smartClean, .largeFiles, .duplicates]
    private static let goalKey = "TinyFindSpaceGoal"

    /// How much the person asked for; nil before they did, and once they put it away.
    private(set) var goal: UInt64?
    private(set) var phase: Phase = .picking
    /// The files and copies picked, by `FindSpaceItem.id`. A group's ticks are Smart Clean's own.
    private(set) var picked: Set<String> = []
    /// Why nothing was cleaned, or why a pick was refused.
    var problem: String?
    /// Stop was pressed: what runs ends at its next item and nothing else starts.
    private(set) var stopping = false
    let scan: ScanEverythingState
    /// The tools the last press scanned: the others still had a list.
    private(set) var scanned: Set<ScanEverythingTool> = []
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        scan = ScanEverythingState(now: now)
    }

    /// The goal a relaunch resumes (`PendingScan.findSpace`), from before macOS reopened the app.
    var keptGoal: UInt64? { (defaults.object(forKey: Self.goalKey) as? Int).flatMap { $0 > 0 ? UInt64($0) : nil } }
    var isFinding: Bool { scan.phase == .running }
    var isBusy: Bool { phase == .asking || phase == .cleaning }
    /// The board may have something to say of it while the sheet is closed; `AppState.findSpaceLine` says what, nothing with no pick.
    var hasLine: Bool { goal != nil }
    /// A goal to go on with.
    var isOpen: Bool {
        if case .done = phase { return false }
        return goal != nil
    }

    /// A goal typed in Search. The picks made for an earlier one stay.
    func begin(_ goal: UInt64) {
        guard !isBusy else { return }
        self.goal = goal
        phase = .picking
        problem = nil
        defaults.set(Int(clamping: goal), forKey: Self.goalKey)
    }

    func scans(_ tools: Set<ScanEverythingTool>) { scanned = tools }

    /// The person is done with it: nothing stays picked.
    func putAway() {
        guard !isBusy else { return }
        goal = nil
        picked = []
        phase = .picking
        problem = nil
        defaults.removeObject(forKey: Self.goalKey)
    }

    func toggle(_ id: String) {
        guard phase == .picking, !isFinding else { return }
        problem = nil
        if picked.remove(id) == nil { picked.insert(id) }
    }

    func ask() {
        problem = nil
        stopping = false
        phase = .asking
    }

    /// Cancelled, or no confirmation came: the picks stand.
    func backToPicking(_ problem: String? = nil) {
        phase = .picking
        stopping = false
        self.problem = problem
    }

    func clean() { phase = .cleaning }
    func stop() { if phase == .cleaning { stopping = true } }

    /// The run ended. One that took nothing goes back to the picks with its reason.
    func finish(_ result: FindSpaceResult) {
        if result.didNothing {
            backToPicking(result.problems.isEmpty ? FindSpaceSheet.nothingCleaned : result.problems.joined(separator: " "))
        } else {
            picked = []
            stopping = false
            defaults.removeObject(forKey: Self.goalKey)
            phase = .done(result)
        }
    }
}

/// The sheet's words, from plain values.
struct FindSpaceSheet: Equatable {
    enum Content: Equatable {
        case finding(String)
        case picking
        case cleaning
        case done(FindSpaceResult)
    }

    struct Segment: Equatable, Identifiable {
        let id: String
        /// Its part of the bar's whole width.
        let share: Double
        let isSafe: Bool
        let symbol: String
        /// The file whose picture stands on it; nil for a group.
        let path: String?
    }

    let goal: UInt64
    let items: [FindSpaceItem]
    let content: Content
    /// Why there may be more than the cards show.
    var notes: [String] = []
    var problem: String?
    var freeNow: UInt64?

    var isDone: Bool { if case .done = content { true } else { false } }
    var safe: [FindSpaceItem] { items.filter(\.isSafe) }
    var yours: [FindSpaceItem] { items.filter { !$0.isSafe } }
    var pickedItems: [FindSpaceItem] { items.filter(\.isPicked) }
    var picked: UInt64 { Self.sum(pickedItems) }
    var pickedMark: CleanSizeMark { CleanSizeMark.combined(pickedItems.map(\.mark)) }
    /// What everything would give, a group partly ticked in full.
    var found: UInt64 { items.reduce(UInt64(0)) { $0.saturatingAdd(max($1.bytes, $1.available ?? 0)) } }
    var isReached: Bool { picked >= goal }
    /// Everything together stays under the goal.
    var isShort: Bool { found < goal }

    private static func sum(_ items: [FindSpaceItem]) -> UInt64 { items.reduce(UInt64(0)) { $0.saturatingAdd($1.bytes) } }

    // MARK: The bar

    /// The bar's whole width in bytes: the goal, or the picks once they pass it.
    private var whole: Double { Double(max(goal, picked, 1)) }
    /// Where the goal stands on the bar, 0 to 1.
    var goalShare: Double { min(1, Double(goal) / whole) }
    var segments: [Segment] {
        (safe + yours).filter { $0.isPicked && $0.bytes > 0 }.map { .init(id: $0.id, share: Double($0.bytes) / whole, isSafe: $0.isSafe, symbol: $0.symbol, path: $0.path) }
    }

    // MARK: Words

    static let title = "Find space"
    static let nothingDeleted = "Nothing is deleted"
    static let pickHint = "Click what you don’t need. The bar fills up."
    static let safeTitle = "Safe to clean"
    static let safeLine = "Your Mac makes these again"
    static let yoursTitle = "You decide"
    static let yoursLine = "Never picked for you"
    static let clean = "Clean"
    static let emptyTrash = "Empty Trash…"
    static let nothingFound = "Nothing to clean"
    static let nothingCleaned = "Nothing was cleaned."
    static let trashUnsure = "TinySift could not confirm the Trash was emptied, so your files were not moved."
    static let filesStay = "Your files were not moved."
    static let stoppedLine = "Stopped. The rest was left where it is."
    static let pickFirst = "Pick something first"

    /// A goal as it was typed: `50 GB`.
    var goalText: String { SpaceGoal.words(goal) }

    var headline: String {
        switch content {
        case .finding: "Finding \(goalText)…"
        case .cleaning: "Cleaning…"
        case .done(let result): Self.headline(result)
        case .picking:
            if items.isEmpty { Self.nothingFound }
            else if isReached { "You reached \(goalText)" }
            else if isShort { "\(CleanFigure.amount(found, mark: CleanSizeMark.combined(items.flatMap { [$0.mark, $0.availableMark ?? $0.mark] }))) to clean on your Mac" }
            else { "Pick \(CleanFigure.sizeText(goal - picked)) more" }
        }
    }

    var line: String {
        switch content {
        case .finding(let place): "\(place). \(Self.nothingDeleted)."
        case .cleaning: "Keep this Mac awake until it’s done."
        case .done(let result): resultLine(result)
        case .picking:
            if items.isEmpty { Self.nothingDeleted }
            else if isReached { "Look it over, then clean." }
            else if isShort { "\(CleanFigure.sizeText(goal - found)) short of \(goalText). This is everything TinySift found." }
            else { Self.pickHint }
        }
    }

    private static func headline(_ result: FindSpaceResult) -> String {
        if result.freed > 0 { return "\(CleanFigure.amount(result.freed, mark: result.freedMark)) freed" }
        if result.trashed > 0 { return "\(CleanFigure.amount(result.trashed, mark: result.trashedMark)) moved to the Trash" }
        return result.requested > 0 ? "macOS is removing \(CleanFigure.sizeText(result.requested))" : "Cleaned"
    }

    private func resultLine(_ result: FindSpaceResult) -> String {
        var lines: [String] = []
        if result.trashed > 0 {
            lines.append(result.freed > 0 ? "\(CleanFigure.amount(result.trashed, mark: result.trashedMark)) waits in the Trash. Empty it to get that space too."
                : "Empty the Trash to get the space.")
        }
        if result.requested > 0, result.freed > 0 || result.trashed > 0 { lines.append("macOS is removing \(CleanFigure.sizeText(result.requested)) more by itself.") }
        if lines.isEmpty, let freeNow { lines.append("\(ResourceFormat.diskSize(freeNow)) free now.") }
        return (lines + result.problems).joined(separator: " ")
    }

    var pickedText: String { picked == 0 ? "Nothing picked" : "\(CleanFigure.amount(picked, mark: pickedMark)) picked" }
    var cleanTitle: String { picked == 0 ? Self.clean : "\(Self.clean) \(CleanFigure.amount(picked, mark: pickedMark))…" }
    /// The bar for VoiceOver.
    var spokenBar: String { "\(CleanSizeMark.spoken(written: pickedText)) of \(goalText)" }

    /// A tool that has no list, and why what is shown may not be all.
    static func missing(_ tools: [ScanEverythingTool]) -> String? {
        guard !tools.isEmpty else { return nil }
        return "\(SmartCleanCards.list(tools.map(\.title))) did not finish, so there may be more."
    }

    // MARK: The confirmation

    /// One question for everything picked. `smart` is Smart Clean's own, whose sentences and box to delete for good stand. `groups` names every
    /// group of its preview, before the rows it has itself and with the box ticked too; the files, as the tools' previews list them, are
    /// named one by one.
    static func confirmation(smart: ConfirmationCopy?, groups: [ConfirmationCopy.Row], files: [FfiLargeFile], copies: FfiDuplicatesPreview?) -> ConfirmationCopy {
        let moving = files.reduce(UInt64(0)) { $0.saturatingAdd($1.freesBytes) }.saturatingAdd(copies?.freesBytes ?? 0)
        let count = files.count + Set((copies?.items ?? []).map { "\($0.groupId)/\($0.memberId)" }).count
        guard smart != nil || count > 0 else { return ConfirmationCopy(title: "", message: "", confirmLabel: clean, isDestructive: false) }
        let exact = files.allSatisfy(\.freesIsExact) && copies?.freesIsExact != false
        let size = CleanFigure.amount(moving, mark: exact ? .exact : .upTo), items = count == 1 ? "1 file" : "\(ResourceFormat.count(count)) files"
        let trash = count == 0 ? "" : "\(items), \(size), \(count == 1 ? "goes" : "go") to the Trash. The space is free once you empty it."
        let rows = files.sorted { $0.freesBytes > $1.freesBytes }.map { file in
            ConfirmationCopy.Row(id: file.path, title: file.title, caption: FolderScopePath.display((file.path as NSString).deletingLastPathComponent),
                                 warning: file.groupKind == .onlyCopy ? LargeFilesGroup.onlyCopy.title : nil, trailing: LargeFilesFigure(files: [file]).text)
        } + copyRows(copies)
        guard let smart else {
            var copy = ConfirmationCopy(title: "Move \(items) to the Trash?", message: trash, confirmLabel: "Move to Trash", isDestructive: false)
            copy.rows = rows
            return copy
        }
        func joined(_ title: String, _ message: String, _ label: String, _ red: Bool, _ named: [ConfirmationCopy.Row]) -> ConfirmationCopy {
            var copy = ConfirmationCopy(title: title, message: [message, trash].filter { !$0.isEmpty }.joined(separator: " "), confirmLabel: label,
                                        isDestructive: red, cancelLabel: smart.cancelLabel, detail: smart.detail)
            copy.rows = groups + named + rows
            copy.paths = smart.paths
            copy.pathsMore = smart.pathsMore
            copy.note = smart.note
            copy.warning = smart.warning
            copy.sections = smart.sections
            copy.trashFolder = smart.trashFolder
            return copy
        }
        var copy = joined(smart.title, smart.message, count == 0 ? smart.confirmLabel : clean, smart.isDestructive, smart.rows)
        if let tick = smart.tick {
            let ticked = joined(tick.title, tick.message, tick.confirmLabel, true, tick.rows)
            copy.tick = ConfirmationCopy.Tick(label: tick.label, note: tick.note, startsOn: tick.startsOn, ids: tick.ids, title: ticked.title,
                                              message: ticked.message, confirmLabel: ticked.confirmLabel, rows: ticked.rows, stays: tick.stays)
        }
        return copy
    }

    /// The copies that go, each by its own name and folder, with where the one that stays is.
    private static func copyRows(_ preview: FfiDuplicatesPreview?) -> [ConfirmationCopy.Row] {
        guard let preview else { return [] }
        let keepers = Dictionary(preview.keepers.map { ($0.groupId, $0.path) }, uniquingKeysWith: { first, _ in first })
        return preview.items.map { item in
            ConfirmationCopy.Row(id: "\(item.groupId)/\(item.memberId)", title: (item.path as NSString).lastPathComponent,
                                 caption: keepers[item.groupId].map { "Stays: \(FolderScopePath.display($0))" })
        }
    }
}
