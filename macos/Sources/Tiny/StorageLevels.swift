import Foundation
import Observation
import TinyEngine

// The Storage level stack and its breadcrumb.

/// A level of Storage below its breakdown.
enum StorageLevel: Hashable, Sendable {
    /// The app table (A1 to A7, A15): today's Apps page until track 1's table replaces `LookApplicationsLevel`.
    case applications
    /// A measured group's largest items (A12).
    case group(FfiDiskGroup)
    /// What the walk could not read, its causes and the one action (WF12).
    case notMeasured
    /// The folder `StorageState` shows; its own trail (root to the folder) is `StorageState.crumbs`.
    case folder

    /// Its name in the crumb, and the toolbar's title in a compact window.
    var name: String {
        switch self {
        case .applications: "Applications"
        case .group(let group): LookDiskGroups.name(group)
        case .notMeasured: "Not measured"
        case .folder: "Folder"
        }
    }
}

/// Where Storage is: the levels opened below the breakdown, kept for the app's run, so leaving Storage and coming back reopens the level
/// left (A8 Inferred). The row just left is lit briefly on the level shown again (A11).
@MainActor @Observable
final class StorageLevels {
    /// The row to light and a count that changes with each return, so a second return to the same row lights it again.
    struct Lit: Equatable {
        let row: String
        let serial: Int
    }

    private(set) var stack: [StorageLevel] = []
    private(set) var lit: Lit?
    @ObservationIgnored private var serial = 0

    /// The level shown; nil at the breakdown.
    var current: StorageLevel? { stack.last }
    var atTop: Bool { stack.isEmpty }

    /// One level down. A folder over a folder stays one level: `StorageState` walks inside it.
    func open(_ level: StorageLevel) {
        guard !(level == .folder && current == .folder) else { return }
        stack.append(level)
        lit = nil
    }

    /// The stack replaced: `[level]`, or the breakdown for nil.
    func reset(to level: StorageLevel?) {
        stack = level.map { [$0] } ?? []
        lit = nil
    }

    /// One level up; `row` is lit on the level shown again.
    func back(lighting row: String?) {
        guard !stack.isEmpty else { return }
        stack.removeLast()
        light(row)
    }

    /// Back to `depth` levels below the breakdown (0 is the breakdown).
    func pop(to depth: Int, lighting row: String?) {
        guard depth >= 0, depth < stack.count else { return }
        stack.removeLast(stack.count - depth)
        light(row)
    }

    /// Lights `row` on the level shown now (a folder walked up inside the folder level, Smart Clean's Back to Storage).
    func light(_ row: String?) {
        serial += 1
        lit = row.map { Lit(row: $0, serial: serial) }
    }

    /// The light went out: forget it, unless another return lit a row since.
    func fade(_ done: Lit) {
        if lit == done { lit = nil }
    }

    /// The row a level stands for on the level above it: a breakdown row's id (`LookDiskRow.id`), or a folder's path on a group's level.
    static func row(of level: StorageLevel, folder: String?) -> String? {
        switch level {
        case .applications: "group:\(LookDiskGroups.name(.applications))"
        case .group(let group): "group:\(LookDiskGroups.name(group))"
        case .notMeasured: LookDiskRows.gapID
        case .folder: folder
        }
    }

    /// How long a returned-to row stays lit before it fades (A11: about 1 s).
    static let litSeconds = 1.0
}

/// One step of the crumb (`Macintosh HD › Documents › Downloads`, A11): every step but the last is a button.
struct StorageCrumb: Identifiable, Equatable {
    enum Target: Equatable {
        /// The breakdown.
        case top
        /// `depth` levels below the breakdown.
        case level(Int)
        /// A folder between the folder level's root and the folder shown.
        case folder(String)
    }

    let name: String
    let target: Target
    let current: Bool
    var id: String {
        switch target {
        case .top: "top"
        case .level(let depth): "level:\(depth)"
        case .folder(let path): "folder:\(path)"
        }
    }

    /// The crumb for `stack`: the disk, then each level; the folder level spells out its trail (`folders`, root first).
    static func trail(disk: String, stack: [StorageLevel], folders: [(name: String, path: String)]) -> [StorageCrumb] {
        var steps = [StorageCrumb(name: disk, target: .top, current: stack.isEmpty)]
        for (index, level) in stack.enumerated() {
            let last = index == stack.count - 1
            if level == .folder, !folders.isEmpty {
                for (at, folder) in folders.enumerated() {
                    steps.append(StorageCrumb(name: folder.name, target: at == 0 && !last ? .level(index + 1) : .folder(folder.path),
                                              current: last && at == folders.count - 1))
                }
            } else {
                steps.append(StorageCrumb(name: level.name, target: .level(index + 1), current: last))
            }
        }
        return steps
    }
}
