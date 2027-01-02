import Foundation
import TinyEngine

// What the Large Files list shows under its two filters (LV-L5 "Size" and "Lens", section 5 Large
// Files details; mock, `nLarge`). Logic only, no SwiftUI.
// Core scans once at its floor and tags each row with a lens (`FfiLargeFile.lens`); the app filters its own list, so a change of filter
// keeps the picks. A filter only hides rows: it never regroups them, never unpicks them, and Move to Trash takes every pick, shown or not,
// so the toolbar says how many picks a filter hides (FE-D3: the figure on the control is what it takes).
//
// Public API
//   LargeFilesLens                  a row's kind for the chips: video, installer or disk image, archive, virtual machine, audio, other
//   LargeFilesFilter                the kind shown (nil: every kind), where groups 3 and 4 start and the age; `shows(_:)`, `count(of:in:)`
//   LargeFilesSummary               the strip's figure: groups 1 to 4 at this size, whatever kind is shown; never a device backup
//   LargeFilesPickLine              the toolbar's picked line: every pick, and how many of them the filters hide

/// LV-L5's lens, by core's identifier (`lens.rs`). The order is the chips' (mock `LG_KIND`).
enum LargeFilesLens: String, CaseIterable, Sendable {
    case video
    case installer
    case archive
    case virtualMachine = "virtual_machine"
    case audio
    case other

    init(file: FfiLargeFile) { self = LargeFilesLens(rawValue: file.lens) ?? .other }

    /// On the chip (mock `LG_KIND`'s short name).
    var name: String {
        switch self {
        case .video: "Video"
        case .installer: "Disk images"
        case .archive: "Archives"
        case .virtualMachine: "Virtual machines"
        case .audio: "Audio"
        case .other: "Other"
        }
    }

    /// For the tooltip and VoiceOver.
    var fullName: String {
        switch self {
        case .video: "Video"
        case .installer: "Installer or disk image"
        case .archive: "Archive"
        case .virtualMachine: "Virtual machine"
        case .audio: "Audio"
        case .other: "Other"
        }
    }

    /// The empty filter's sentence: "No video files at this size".
    var plural: String {
        switch self {
        case .video: "video files"
        case .installer: "installers or disk images"
        case .archive: "archives"
        case .virtualMachine: "virtual machines"
        case .audio: "audio files"
        case .other: "other files"
        }
    }

    /// The SF Symbol of the mock's icon table (`page=icons`: `play`, `disk`, `layers`, `cpu`, `audio`, `doc`).
    var symbol: String {
        switch self {
        case .video: "play.rectangle"
        case .installer: "opticaldiscdrive"
        case .archive: "archivebox"
        case .virtualMachine: "macwindow"
        case .audio: "waveform"
        case .other: "doc"
        }
    }

    /// The one kind that lives in "Remove these elsewhere": its chip lists group 5's rows too, which are not in the total.
    static let notInTotal = "not in the total"
}

extension FfiLargeFile {
    var lensKind: LargeFilesLens { LargeFilesLens(file: self) }
    /// Core's group; nil for one this build does not know.
    var groupKind: LargeFilesGroup? { LargeFilesGroup(rawValue: group) }
    /// The bytes the size filter compares (LV-L5); nil for a row it never hides. Groups 3 and 4 by what they free, and a file that frees
    /// nothing the home walk handed over (core's `followsSizeFilter`, FN1) by the size it shares: the walk hands those over from the
    /// groups 3 and 4 minimum, so a scan at core's floor shows no more of them at 500 MB than a scan at 500 MB did.
    var sizeFilterBytes: UInt64? {
        if groupKind == .onlyCopy || groupKind == .otherLarge { return freesBytes }
        return followsSizeFilter ? sharedBytes ?? freesBytes : nil
    }
}

struct LargeFilesFilter: Equatable, Sendable {
    /// The kind the list shows; nil shows every kind.
    var kind: LargeFilesLens?
    /// Groups 3 and 4 list from here; the other groups keep the scan's own floors.
    var minBytes: UInt64
    /// How long ago a file last changed, at least; every group follows it.
    var age: LargeFilesAge = .any
    /// `age` measured from when it was picked, so a list never changes by itself.
    private(set) var newestShown: Int64?

    init(kind: LargeFilesLens?, minBytes: UInt64, age: LargeFilesAge = .any, now: Date = Date()) {
        self.kind = kind
        self.minBytes = minBytes
        self.age = age
        newestShown = age.newestShown(at: now)
    }

    /// The same limits with another kind.
    func with(kind: LargeFilesLens?) -> LargeFilesFilter {
        var filter = self
        filter.kind = kind
        return filter
    }

    /// UR-L2: the size chip's label, the current floor in the words `500 MB or larger`.
    var floorLabel: String { "\(floorShort) or larger" }

    /// The floor alone (`500 MB`), for a chip row with no room for the whole label.
    var floorShort: String { LargeFilesFigure(bytes: minBytes, isExact: true).text }

    /// The size filter alone: a file of groups 3 and 4 under it is hidden, and so is a file that frees nothing the walk met at that size;
    /// every other row is untouched.
    func passesSize(_ file: FfiLargeFile) -> Bool { file.sizeFilterBytes.map { $0 >= minBytes } ?? true }

    /// The age filter alone. A file whose change date is not known stays: hiding it would claim an age nobody checked.
    func passesAge(_ file: FfiLargeFile) -> Bool {
        guard let newestShown, let changed = file.lastChanged else { return true }
        return changed <= newestShown
    }

    /// Size and age, whatever the kind: what the figure above the list counts.
    func passesLimits(_ file: FfiLargeFile) -> Bool { passesSize(file) && passesAge(file) }

    /// The empty list's sentence: `No video files at this size`.
    var emptyTitle: String { "No \(kind?.plural ?? "large files") at this size\(age == .any ? "" : " and age")" }

    /// The kind filter alone. "Remove these elsewhere" shows only under every kind and under Virtual machines (section 5), so a chip's
    /// count is the number of rows the list then shows.
    func passesKind(_ file: FfiLargeFile) -> Bool {
        guard let kind else { return true }
        if file.isElsewhere && kind != .virtualMachine { return false }
        return file.lensKind == kind
    }

    func shows(_ file: FfiLargeFile) -> Bool { passesLimits(file) && passesKind(file) }

    /// A chip's count: the rows the list shows at this size when that kind is picked.
    func count(of kind: LargeFilesLens, in files: [FfiLargeFile]) -> Int {
        files.filter(with(kind: kind).shows).count
    }

    /// The Virtual machines chip says its rows are listed only while none of them can be moved from here.
    static func machinesListedOnly(_ files: [FfiLargeFile], minBytes: UInt64) -> Bool {
        let machines = files.filter(LargeFilesFilter(kind: .virtualMachine, minBytes: minBytes).shows)
        return machines.allSatisfy(\.isElsewhere)
    }

    /// `· 12 GB, not in the total`: what the listed machines take, so the largest things on a Mac are not only a count.
    func machinesNote(_ files: [FfiLargeFile]) -> String {
        let machines = files.filter(with(kind: .virtualMachine).shows)
        return "· \(LargeFilesFigure(files: machines).text), \(LargeFilesLens.notInTotal)"
    }

    /// `· 3 not in the total`: the device backups a kind's rows hold; nil without one.
    func backupsNote(_ kind: LargeFilesLens, _ files: [FfiLargeFile]) -> String? {
        let backups = files.filter { $0.isDeviceBackup && with(kind: kind).shows($0) }.count
        return backups == 0 ? nil : "· \(backups) \(LargeFilesLens.notInTotal)"
    }
}

/// The summary strip (section 5): what Move to Trash could take at this size (groups 1 to 4; group 5 frees nothing from here, and a device
/// backup may be the only copy of a phone, so neither is offered as space to win) and how
/// many files that is. The kind filter does not change it, so a chip never moves the figure above the list.
struct LargeFilesSummary: Equatable {
    let total: LargeFilesFigure
    let files: Int

    init(found: [FfiLargeFile], filter: LargeFilesFilter) {
        let counted = found.filter { $0.countsInTotal && filter.passesLimits($0) }
        total = LargeFilesFigure(files: counted)
        files = counted.count
    }

    var figure: CleanFigure { CleanFigure(bytes: total.bytes, mark: total.mark) }

    /// The table's footer: `1 of 3 picked · 156.3 MB` (every pick, shown or not, and their figure); `None of 3 picked`. Its total is
    /// this summary's count, the hero's, so a file under the size filter is in neither.
    func footer(picked: [FfiLargeFile]) -> String {
        picked.isEmpty ? "None of \(files) picked" : "\(picked.count) of \(files) picked · \(LargeFilesFigure(files: picked).text)"
    }
}

/// The toolbar's picked line (LV-L4): the picks Move to Trash takes, all of them, and how many the filters hide (mock `pickLine`).
struct LargeFilesPickLine: Equatable {
    /// Every pick: what Move to Trash takes.
    let picked: [FfiLargeFile]
    /// The picks the filters hide; nil when none is hidden.
    let hidden: Int?

    init(picked: [FfiLargeFile], filter: LargeFilesFilter) {
        self.picked = picked
        let count = picked.filter { !filter.shows($0) }.count
        hidden = count == 0 ? nil : count
    }

    /// "3 picked · 1.31 GB", or "3 picked · 2 hidden by filter"; nil with nothing picked.
    var text: String? {
        guard !picked.isEmpty else { return nil }
        return hidden.map { "\(picked.count) picked · \($0) hidden by filter" } ?? figureText
    }

    /// "3 picked · 1.31 GB", the hover text of a line that names hidden picks, so the figure Move takes is always one hover away.
    var figureText: String { "\(picked.count) picked · \(LargeFilesFigure(files: picked).text)" }
}
