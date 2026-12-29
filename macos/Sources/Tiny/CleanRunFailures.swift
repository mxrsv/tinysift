import Foundation
import TinyEngine

// What a Clean run could not remove, grouped by cause (RM2, SL8, AC-H4, AC-H9): one plain
// sentence per cause with its size and one action. Core's raw error text never reaches the screen; it stays in the run report.
// Logic only, no SwiftUI.
//
// Public API
//   CleanFailureGroup.groups(_:trashRows:)   the report's failures and skips by cause, largest first; what Stop left is not in them
//   CleanFailureGroup.Action                 the one thing a person can do about a group
//   CleanCopy.causeLine(_:)                  the short per-item line the release screen's rows show

struct CleanFailureGroup: Equatable, Identifiable {
    enum Kind: Hashable, CaseIterable {
        case noPermission
        /// The Trash row failed because macOS did not let TinySift ask Finder to empty it (Automation, not Full Disk Access).
        case automation
        case inUse
        /// Another account or root owns it, and the run was deleting it for good: the one cause whose action is a command.
        case needsAdministrator
        /// Another account or root owns it, and the run was not deleting it for good (today: a move to the Trash). Never
        /// answered with a command: `sudo rm -rf` deletes for good what the person agreed to move somewhere they can take it
        /// back from.
        case leftForAdministrator
        case protectedByMacos, changedSinceScan, alreadyGone
        /// Not even a move to the Trash fits: macOS refuses it on a full volume, while deleting still works.
        case diskFull
        case other
    }

    enum Action: Equatable {
        /// Full Disk Access, through the app's own guide.
        case allowAccess
        /// System Settings → Privacy & Security → Automation.
        case automationSettings
        case scanAgain
        /// `sudo rm -rf` of the group's paths, for Terminal.
        case copyCommand(String)
        case reveal(String)

        /// One word per action across the board's surfaces (owner, 2026-12-17): the Full Disk Access guide is `Allow Full Disk Access`
        /// wherever it opens, a button's words are in title case, and Finder's is `Show in Finder`.
        var title: String {
            switch self {
            case .allowAccess: PermissionCopy.allowFullDisk
            case .automationSettings: "Automation Settings…"
            case .scanAgain: "Scan Again"
            case .copyCommand: "Copy Command"
            case .reveal: "Show in Finder"
            }
        }
    }

    let kind: Kind
    let count: Int
    /// What is still there (core's measured leftover for a failed removal, the scan's size for a skip).
    let bytes: UInt64
    let paths: [String]
    /// At least one item is held by a running process that is not its own app (a shell working in the folder, a background
    /// helper): the sentence then stops promising that quitting an app frees it. Only the in-use group carries it.
    var heldByProcess = false
    /// Each path's own leftover, in `paths`' order, from the same report figure `bytes` adds up (widget-board D156): the Result sheet's
    /// Stayed row lists them largest first. Empty where a group was built without the report (scenes, older checks).
    var sizes: [UInt64] = []

    var id: Kind { kind }

    /// Gone before Clean reached it: counted, not a failure, so not in what could not be removed.
    var isFailure: Bool { kind != .alreadyGone }

    var sentence: String {
        let size = CleanCopy.bytes(bytes)
        return switch kind {
        case .noPermission: "\(size) needs Full Disk Access before TinySift can remove it."
        case .automation: "The Trash wasn’t emptied: macOS hasn’t let TinySift ask Finder to empty it (\(size))."
        case .inUse where heldByProcess: "\(size) is in use. Quit the app or end the process using it, then scan again."
        case .inUse: "\(size) is in use by an open app. Quit it, then scan again."
        case .needsAdministrator: "\(size) needs an administrator. The command deletes it for good: paste it in Terminal, then scan again."
        case .leftForAdministrator: "\(size) stays where it is. Only an administrator can move it."
        case .protectedByMacos: "\(size) is protected by macOS, so it stays."
        case .changedSinceScan: "\(size) changed since the scan, so TinySift left it alone."
        case .alreadyGone: "\(size) was already gone."
        case .diskFull: "\(size) stayed because the disk is full. Empty the Trash, then clean again."
        case .other: "\(size) couldn’t be removed."
        }
    }

    var action: Action? {
        switch kind {
        case .noPermission: .allowAccess
        case .automation: .automationSettings
        case .inUse, .changedSinceScan, .diskFull: .scanAgain
        case .needsAdministrator: .copyCommand(SmartCleanManual.adminCommand(paths: paths))
        case .leftForAdministrator, .protectedByMacos, .other: paths.first.map(Action.reveal)
        case .alreadyGone: nil
        }
    }

    /// The report left something it was asked to remove: a result with any cause but "already gone" (`isFailure`).
    static func leftSome(_ report: FfiRemovalReport) -> Bool {
        report.results.contains { result in kind(of: result, trashRows: []).map { $0 != .alreadyGone } ?? false }
    }

    /// The report's results that carry a cause, by cause, largest first. A result without one (removed, moved, requested, kept by
    /// a saved rule, or not attempted because the person pressed Stop) is in no group. `trashRows`: the Trash row's candidate IDs.
    static func groups(_ report: FfiRemovalReport, trashRows: Set<String>) -> [CleanFailureGroup] {
        var counts: [Kind: Int] = [:], bytes: [Kind: UInt64] = [:], paths: [Kind: [String]] = [:], sizes: [Kind: [UInt64]] = [:]
        var byProcess = false
        for result in report.results {
            guard let kind = kind(of: result, trashRows: trashRows) else { continue }
            if kind == .inUse, isHeldByProcess(result) { byProcess = true }
            counts[kind, default: 0] += 1
            let leftover = left(result)
            bytes[kind] = bytes[kind, default: 0].saturatingAdd(leftover)
            paths[kind, default: []].append(result.path)
            sizes[kind, default: []].append(leftover)
        }
        return Kind.allCases.compactMap { kind in
            counts[kind].map {
                CleanFailureGroup(kind: kind, count: $0, bytes: bytes[kind] ?? 0, paths: paths[kind] ?? [], heldByProcess: kind == .inUse && byProcess,
                                  sizes: sizes[kind] ?? [])
            }
        }
        .sorted { $0.bytes != $1.bytes ? $0.bytes > $1.bytes : Kind.allCases.firstIndex(of: $0.kind)! < Kind.allCases.firstIndex(of: $1.kind)! }
    }

    /// Skipped because a running process holds the item, whatever that process is; an item whose own app runs is `appRunning`.
    static func isHeldByProcess(_ result: FfiRemovalResult) -> Bool {
        if case .skipped(reason: .heldByProcess, detail: _) = result.outcome { true } else { false }
    }

    static func kind(of result: FfiRemovalResult, trashRows: Set<String>) -> Kind? {
        guard let cause = result.cause, ![.removed, .movedToTrash, .requested].contains(result.extent) else { return nil }
        if trashRows.contains(result.candidateId), case .failed(.automationDenied, _, _) = result.outcome { return .automation }
        return switch cause {
        case .noPermission: .noPermission
        case .automationDenied: .automation
        case .inUse: .inUse
        case .needsAdministrator: wasDeletingForGood(result) ? .needsAdministrator : .leftForAdministrator
        case .protectedByMacos: .protectedByMacos
        case .changedSinceScan: .changedSinceScan
        case .alreadyGone: .alreadyGone
        case .diskFull: .diskFull
        case .other: .other
        }
    }

    /// Whether the failed step was a permanent delete of the item itself, the only case the command matches what the person
    /// agreed to. Anything else stays without one: a refused move to the Trash, the Trash row (its path is the Trash folder),
    /// a tool's failure, and any cause core may one day report before it has chosen a route.
    private static func wasDeletingForGood(_ result: FfiRemovalResult) -> Bool {
        if case .failed(.deleteFailed, _, _) = result.outcome { return true }
        return false
    }

    /// What is left of an item: core measures it after a failed removal; a skip or an unattempted item is still its scan size.
    static func left(_ result: FfiRemovalResult) -> UInt64 {
        guard case .failed = result.outcome else { return result.sizeBytes }
        if result.bytesLeft > 0 || result.extent == .partlyRemoved { return result.bytesLeft }
        return result.sizeBytes
    }
}

extension CleanCopy {
    /// The release screen's line under a failed or skipped row: what happened and why, in plain words; never core's detail text.
    /// Nil when the row has no cause to explain (not attempted after Stop, kept by a saved rule).
    static func causeLine(_ result: FfiRemovalResult, trashRows: Set<String>) -> String? {
        let partly = result.extent == .partlyRemoved
            ? "Partly removed: \(bytes(result.bytesFreed)) freed, \(bytes(result.bytesLeft)) left. " : ""
        guard let kind = CleanFailureGroup.kind(of: result, trashRows: trashRows) else { return partly.isEmpty ? nil : partly }
        let why = switch kind {
        case .noPermission: "Needs Full Disk Access."
        case .automation: "macOS hasn’t let TinySift ask Finder to empty the Trash."
        case .inUse where CleanFailureGroup.isHeldByProcess(result): "In use by a running process. Scan again once it has ended."
        case .inUse: "In use by an open app. Quit it, then scan again."
        case .needsAdministrator: "Needs an administrator."
        case .leftForAdministrator: "Only an administrator can move it."
        case .protectedByMacos: "Protected by macOS."
        case .changedSinceScan: "Changed since the scan. Scan again."
        case .alreadyGone: "Already gone."
        case .diskFull: "The disk is full. Empty the Trash, then clean again."
        case .other: "Couldn’t be removed."
        }
        return partly + why
    }
}
