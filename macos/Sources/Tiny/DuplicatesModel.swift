import Foundation
import TinyEngine

// The Duplicates page's pure logic (spec tiny-cli 2026-12-04-duplicates-page): the switch that lists it, the kinds its chips filter by,
// the keeper's reason in words, and one group's figures and tick rules for the keeper it has. Core owns what is identical, which copy
// is suggested and what removing each copy frees (`duplicates_scan`, `duplicates_evaluate`); this only reads those figures. Nothing here
// moves a file.
//
// Public API
//   DuplicatesSwitch.built           the page is listed: development builds only, until the maintainer turns it on for release
//   DuplicatesKind                   a group's kind (core's `kind`) and its chip
//   DuplicatesKeepReason.words(_:)   core's keep reason in the page's words; `yourPick` once the user chose
//   DuplicatesFigures                one group with one keeper: what each copy frees, which can be ticked, what a pick frees
//   DuplicatesTick                   a group's tick: off, mixed or on
//   DuplicatesCopy                   the page's words

/// Duplicates ships behind a development-only switch until the maintainer turns it on for release (spec Constraints).
enum DuplicatesSwitch {
    static let built = true
}

/// A group's kind, from core's `kind`, in the chips' order (mock `CHIPS`).
enum DuplicatesKind: String, CaseIterable, Hashable, Sendable {
    case photo, video, document, archive, other

    init(core: String) { self = DuplicatesKind(rawValue: core) ?? .other }

    /// The chip's word.
    var chip: String {
        switch self {
        case .photo: "Photos"
        case .video: "Video"
        case .document: "Documents"
        case .archive: "Archives"
        case .other: "Other"
        }
    }
}

enum DuplicatesKeepReason {
    /// The keeper the user picked in place of core's suggestion (R5).
    static let yourPick = "your pick"

    /// Core's `keep_reason` (rule K1) in the page's words: the rule that actually decided.
    static func words(_ reason: String) -> String {
        switch reason {
        case "not_in_downloads_or_backup": "not in Downloads, Desktop or a backup folder"
        case "original_name": "original name"
        case "oldest_copy": "oldest copy"
        case "shortest_path": "shortest path"
        case "shares_space_outside": "shares its space with a file elsewhere"
        default: "first by path"
        }
    }
}

enum DuplicatesTick: Equatable { case off, mixed, on }

/// One group with one keeper (R4, R7). Built from the scan for the suggested keeper and from `duplicates_evaluate` for the user's pick.
/// A copy core gives no figure and no lock while another copy stays is a clone of others whose family frees its blocks only when every
/// member goes: those copies tick together (`together`), and what they free together is what the whole group frees less every other
/// copy's own figure.
struct DuplicatesFigures: Equatable, Sendable {
    struct Copy: Equatable, Sendable {
        let frees: UInt64
        let lock: FfiDuplicateLock?
    }

    let keeper: String
    let copies: [String: Copy]
    /// Every copy but the keeper going: core's figure for the group with this keeper.
    let all: UInt64
    let exact: Bool
    /// Copies that free their blocks only together (an APFS clone family whose keeper is outside it).
    let together: Set<String>
    let togetherFrees: UInt64

    init(keeper: String, copies: [String: Copy], all: UInt64, exact: Bool) {
        self.keeper = keeper
        self.copies = copies
        self.all = all
        self.exact = exact
        let together = Set(copies.filter { $0.key != keeper && $0.value.lock == nil && $0.value.frees == 0 }.keys)
        self.together = together
        let own = copies.filter { $0.key != keeper && !together.contains($0.key) && $0.value.lock == nil }.values.reduce(UInt64(0)) { $0 &+ $1.frees }
        togetherFrees = together.isEmpty ? 0 : (all > own ? all - own : 0)
    }

    /// The scan's figures, for core's suggested keeper.
    init(group: FfiDuplicateGroup) {
        self.init(keeper: group.keeperId,
                  copies: Dictionary(uniqueKeysWithValues: group.members.map { ($0.id, Copy(frees: $0.freesBytes, lock: $0.lock)) }),
                  all: group.freesBytes, exact: group.freesIsExact)
    }

    /// `duplicates_evaluate`'s answer for `keeper` with every other copy picked.
    init(keeper: String, evaluation: FfiDuplicateGroupEvaluation) {
        self.init(keeper: keeper,
                  copies: Dictionary(uniqueKeysWithValues: evaluation.members.map { ($0.memberId, Copy(frees: $0.freesBytes, lock: $0.lock)) }),
                  all: evaluation.freesBytes, exact: evaluation.freesIsExact)
    }

    /// A copy that frees nothing, the keeper and a locked copy cannot be ticked (R4, R6).
    func tickable(_ id: String) -> Bool {
        guard id != keeper, let copy = copies[id], copy.lock == nil else { return false }
        return copy.frees > 0 || (together.contains(id) && togetherFrees > 0)
    }

    /// What the copies of `members` in this order can tick: the group's tick takes all of them.
    func tickable(in members: [String]) -> [String] { members.filter(tickable) }

    /// What moving `picked` frees once the Trash is emptied: each copy's own figure, and a family's only when all of it goes.
    func frees(_ picked: Set<String>) -> UInt64 {
        var total: UInt64 = 0
        for id in picked where tickable(id) && !together.contains(id) { total &+= copies[id]?.frees ?? 0 }
        if !together.isEmpty, together.isSubset(of: picked) { total &+= togetherFrees }
        return total
    }

    /// A copy's own share while a move runs: a family member counts an even part of what the family frees.
    func share(_ id: String) -> UInt64 {
        if together.contains(id) { return togetherFrees / UInt64(max(together.count, 1)) }
        return tickable(id) ? copies[id]?.frees ?? 0 : 0
    }

    /// The figure a copy's row shows alone (`0 MB` for a family member, as the mock writes it).
    func alone(_ id: String) -> UInt64 { together.contains(id) ? 0 : (copies[id]?.frees ?? 0) }
}

/// The page's words (mock `mock.js`); no em dash in any of them.
enum DuplicatesCopy {
    static let findTitle = "Find Duplicates"
    static let findLine = "Finds files with identical contents in your home folder. Nothing moves until you tick a group, and one copy of each always stays."
    static let neverLine = "It never looks inside apps, packages, the Photos and Music libraries, git projects, Library, hidden folders or files kept only in iCloud."
    static let folderLine = "Finds files with identical contents in this folder. Nothing moves until you tick a group, and one copy of each always stays."
    static let notScanned = "Not scanned yet"
    static let scanning = "Scanning…"
    static let stopped = "Scan stopped"
    static let ready = "Ready to review"
    static let noneFound = "No duplicates found"
    static let movingStatus = "Moving to the Trash"
    static let movedStatus = "Moved to the Trash"
    static let unreadPill = "Some folders couldn’t be read"
    static let busyTitle = "Another operation is running"
    static let busyLine = "Nothing was scanned. Scan again when it finishes."
    static let failedTitle = "The scan couldn’t finish"
    static let busyMessage = "Another operation is running, so nothing was scanned. Scan again when it finishes."
    static let selectedLabel = "Selected to move"
    static let foundLabel = "Found in extra copies"
    static let selected = "Selected"
    static let notSelected = "Not selected"
    static let freeNow = "Free now"
    static let selectAll = "Select all"
    static let moveDisabled = "Move to Trash…"
    static let moveHelp = "Select a group to move its extra copies"
    static let scanAgain = "Scan again"
    static let scanAgainHub = "Scan Again"
    static let stop = "Stop"
    static let done = "Done"
    static let undo = "Undo"
    static let keepFact = "The ticked copies go to the Trash. Undo puts them back."
    static let staysTrailing = "stays"
    static let showCopies = "Show copies"
    static let keepThis = "Keep this copy"
    static let cloneLocked = "clone, frees nothing"
    static let cloneTogether = "clone of the other, frees one copy together"
    static let sharesOutside = "shares its space with a file outside this scan, frees nothing"
    static let keeperChanged = "changed since the scan"
    static let outOfDate = "The list is out of date. Nothing was moved; scan again."
    static let unknownOutcome = "TinySift could not confirm what moved. Check the Trash and the folders before scanning again."

    /// Scanning's stage title and its three figures' labels (R10).
    static func stageTitle(_ stage: DuplicatesStage) -> String {
        switch stage {
        case .listing: "Listing files in your home folder"
        case .comparing: "Comparing files that share a size"
        case .reading: "Reading files that share a size"
        }
    }

    static let checked = "Checked", candidates = "Candidates", read = "Read"

    static func count(_ value: Int) -> String { value.formatted(.number.grouping(.automatic)) }
    static func count(_ value: UInt64) -> String { count(Int(clamping: value)) }

    static func groups(_ count: Int) -> String { "\(Self.count(count)) \(count == 1 ? "group" : "groups")" }
    static func files(_ count: Int) -> String { "\(Self.count(count)) \(count == 1 ? "file" : "files")" }
    static func copies(_ count: Int) -> String { "\(Self.count(count)) \(count == 1 ? "copy" : "copies")" }

    /// `12,4 of 21,8 GB`: bytes read of bytes to read, both in the larger figure's unit.
    static func read(_ done: UInt64, of total: UInt64) -> String {
        let whole = LargeFilesFigure(bytes: total, isExact: true)
        let unit = whole.parts.unit
        let scale: Double = switch unit {
        case "TB": 1e12
        case "GB": 1e9
        case "MB": 1e6
        default: 1e3
        }
        let format = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(1))
        return "\((Double(done) / scale).formatted(format)) of \((Double(total) / scale).formatted(format)) \(unit)"
    }

    /// The hero's line beside the figure.
    static func heroLine(ticked: Int, groups: Int, extra: String, left: Bool) -> String {
        if left { return "\(Self.groups(groups)) left · tick one to move its extra copies" }
        if ticked == 0 { return "\(Self.groups(groups)) · tick a group to move its extra copies" }
        return "\(count(ticked)) of \(Self.groups(groups)) · \(extra) in extra copies"
    }

    /// `Move 17,40 GB to Trash…`.
    static func move(_ figure: String) -> String { "Move \(figure) to Trash…" }

    /// `Keeps ~/Movies/Exports · not in Downloads, Desktop or a backup folder`, as two parts: the folder (cut in the middle) and the
    /// reason, which is never cut.
    static func keeps(_ folder: String) -> String { "Keeps \(folder)" }

    /// The modal's first fact.
    static func keepFact(_ reason: String) -> String { "The copy marked Keep stays where it is (\(reason))." }

    /// The modal's clone fact (mock `why`).
    static func cloneFact(outside: Bool, count: Int) -> String {
        outside ? "The \(count == 2 ? "two" : Self.count(count)) clones free one copy together, and only when \(count == 2 ? "both go" : "all of them go")."
            : "A clone of the copy that stays shares its space, so moving it frees nothing."
    }

    /// The modal's subtitle: `3 files · 3,12 GB each · all under ~/Documents/`.
    static func modalSubtitle(files: Int, each: String, under: String?) -> String {
        "\(Self.files(files)) · \(each) each" + (under.map { " · all under \($0)" } ?? "")
    }

    /// The modal foot: `2 of 2 · 6,24 GB`.
    static func modalFoot(ticked: Int, of all: Int, figure: String) -> String { "\(count(ticked)) of \(count(all)) · \(figure)" }

    static func showMore(_ count: Int) -> String { "Show \(Self.count(count)) more" }

    /// A chip a filter hides that has ticked groups behind it: `· 3 ticked`.
    static func hiddenTicked(_ count: Int) -> String { "· \(Self.count(count)) ticked" }

    /// `Select all video` while a kind chip filters; `Select all` on All.
    static func selectAll(_ kind: DuplicatesKind?) -> String { kind.map { "\(selectAll) \($0.chip.lowercased())" } ?? selectAll }

    /// The foot under the list (R4): groups that share their space and free nothing.
    static func shared(_ count: Int) -> String {
        "\(Self.count(count)) more \(count == 1 ? "group already shares its" : "groups already share their") space and \(count == 1 ? "frees" : "free") nothing"
    }

    // MARK: Empty

    static let emptyTitle = "No duplicates found"
    static let emptyBlockedTitle = "No duplicates in what could be read"

    /// The empty hub's sentence: what was checked, what could not be read, and the groups that free nothing.
    static func emptyLine(checked: UInt64, folder: String?, unreadFolders: Int, unreadFiles: Int, shared: Int) -> String {
        var parts = ["Checked \(count(checked)) files in \(folder.map { "~/\(($0 as NSString).lastPathComponent)" } ?? "your home folder")."]
        if unreadFolders > 0 || unreadFiles > 0 {
            var cant: [String] = []
            if unreadFolders > 0 { cant.append("\(count(unreadFolders)) \(unreadFolders == 1 ? "folder" : "folders") could not be read") }
            if unreadFiles > 0 { cant.append("\(count(unreadFiles)) \(unreadFiles == 1 ? "file" : "files") could not be read to the end") }
            parts.append(cant.joined(separator: ", and ") + ".")
        }
        if shared > 0 {
            parts.append("\(count(shared)) \(shared == 1 ? "group is clones or hard links that already share their" : "groups are clones or hard links that already share their") space, so removing them frees nothing.")
        }
        return parts.joined(separator: " ")
    }

    // MARK: Confirmation (R8)

    static func confirmTitle(_ copies: Int) -> String { "Move \(Self.copies(copies)) to the Trash?" }

    static func confirmMessage(figure: String, groups: Int) -> String {
        "\(figure) from \(Self.groups(groups)). One copy of each stays:"
    }

    static func confirmNote(suggested: Int, picked: Int) -> String {
        let mine = picked > 0 ? ", \(count(picked)) the one you picked" : ""
        return "\(count(suggested)) keep the copy TinySift suggested\(mine). Undo puts them back."
    }

    static func andMore(_ count: Int) -> String { "and \(Self.count(count)) more" }

    static let confirmAction = "Move to Trash"

    // MARK: Run

    static func moving(_ done: Int, of total: Int, freed: String, of figure: String) -> String {
        "Moving \(count(min(done + 1, total))) of \(copies(total)) · \(freed) of \(figure)"
    }

    static func movingButton(_ done: Int, of total: Int) -> String { "Moving \(count(min(done + 1, total))) of \(count(total))…" }

    static func moved(figure: String, copies: Int, groups: Int) -> String {
        "\(figure) in the Trash · \(Self.copies(copies)) from \(Self.groups(groups)). Empty the Trash to get the space back."
    }

    /// `moved` once another Clean emptied the Trash.
    static func emptied(copies: Int, groups: Int) -> String {
        "\(Self.copies(copies)) from \(Self.groups(groups)) moved · the Trash was emptied."
    }

    static func stoppedRun(moved: Int, of total: Int) -> String { "Stopped: \(count(moved)) of \(copies(total)) moved." }

    static let nothingMoved = "Nothing was moved."

    /// A skipped group's line in the done view: `clip-177.mp4: its 1 extra copies stayed, because …`.
    static func skipped(name: String, copies: Int, why: String) -> String {
        "\(name): its \(count(copies)) extra \(copies == 1 ? "copy" : "copies") stayed, because \(why)."
    }

    /// Why a copy stayed, as the done view's line ends.
    static func why(_ reason: FfiSkipReason?) -> String {
        switch reason {
        case .keeperChanged: "the copy that stays changed after the scan"
        case .changed: "it changed after the scan"
        case .missing: "it is no longer there"
        case .heldByProcess, .appRunning: "an app is using it"
        case .kept, .holdsKept: "you always keep it"
        default: "TinySift could not move it safely"
        }
    }

    /// After Undo, a group whose copy chosen to stay could not be set again.
    static func keepLost(name: String) -> String { "\(name): the copy you picked to keep could not be set again. Check which copy stays before moving." }

    static func undone(_ restored: Int, stayed: Int) -> String {
        stayed == 0 ? "\(copies(restored)) put back." : "\(copies(restored)) put back; \(count(stayed)) stayed in the Trash."
    }
}

/// The scan's stage, from core's progress operation (R10).
enum DuplicatesStage: Equatable, Sendable {
    case listing, comparing, reading

    init?(operation: String) {
        switch operation {
        case "list": self = .listing
        case "compare": self = .comparing
        case "read": self = .reading
        default: return nil
        }
    }
}

extension ConfirmationCopy {
    /// R8: the copies, the size, the keepers (up to five, middle-cut; the rest counted) and how many keepers are the suggested ones.
    static func duplicates(copies: Int, figure: String, groups: Int, keepers: [String], suggested: Int) -> ConfirmationCopy {
        let shown = Array(keepers.prefix(DuplicatesLimits.confirmPaths))
        var copy = ConfirmationCopy(title: DuplicatesCopy.confirmTitle(copies), message: DuplicatesCopy.confirmMessage(figure: figure, groups: groups),
                                    confirmLabel: DuplicatesCopy.confirmAction, isDestructive: false)
        copy.paths = shown
        copy.pathsMore = keepers.count > shown.count ? DuplicatesCopy.andMore(keepers.count - shown.count) : nil
        copy.note = DuplicatesCopy.confirmNote(suggested: suggested, picked: keepers.count - suggested)
        return copy
    }
}

enum DuplicatesLimits {
    /// The confirmation names at most five keepers (R8).
    static let confirmPaths = 5
    /// The modal draws eight copies, then `Show N more` (spec worst case).
    static let modalCopies = 8
}

/// How the page writes a copy's place (mock `keeperLine`, `common`): home-relative, the folder of a path, and the folder every copy of
/// a group shares, which the modal names once so 50 copies of one file differ where they differ.
enum DuplicatesPaths {
    /// `~/Movies/Exports/Vacation 2024 Edit.mov`.
    static func display(_ path: String, home: String = NSHomeDirectory()) -> String { FolderScopePath.display(path, home: home) }

    /// `~/Movies/Exports`: the folder a copy sits in.
    static func folder(_ path: String, home: String = NSHomeDirectory()) -> String {
        display((path as NSString).deletingLastPathComponent, home: home)
    }

    /// The folder every path lies under, as `~/Documents/`, when it is deeper than the home itself; nil otherwise (one path, or copies
    /// that share only the home).
    static func shared(_ paths: [String], home: String = NSHomeDirectory()) -> String? {
        guard paths.count > 1 else { return nil }
        let parts = paths.map { (display($0, home: home) as NSString).deletingLastPathComponent.split(separator: "/", omittingEmptySubsequences: false) }
        var common = parts[0]
        for other in parts.dropFirst() {
            var length = 0
            while length < min(common.count, other.count), common[length] == other[length] { length += 1 }
            common = Array(common.prefix(length))
        }
        guard common.count > 1, common.first == "~" else { return nil }
        return common.joined(separator: "/") + "/"
    }

    /// A copy's path with the shared folder dropped (`…/Downloads/Vacation 2024 Edit.mov`); the whole path where none is shared.
    static func within(_ path: String, shared: String?, home: String = NSHomeDirectory()) -> String {
        let shown = display(path, home: home)
        guard let shared, shown.hasPrefix(shared) else { return shown }
        return "…/" + shown.dropFirst(shared.count)
    }
}

extension DuplicatesCopy {
    /// `Created 14 Aug 2025`; nil when core read no creation date.
    static func created(_ seconds: Int64?) -> String? {
        guard let seconds else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "d MMM yyyy"
        return "Created \(formatter.string(from: Date(timeIntervalSince1970: TimeInterval(seconds))))"
    }

    /// A copy whose other hard links lie outside the group: `+1 link`; the paths are in the row's tooltip.
    static func links(_ count: Int) -> String { "+\(Self.count(count)) \(count == 1 ? "link" : "links")" }
}
