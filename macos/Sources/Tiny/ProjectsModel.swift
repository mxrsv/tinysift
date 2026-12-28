import Foundation
import SwiftUI
import TinyEngine

/// The Projects page's figures and rows (spec `2026-12-04-projects-page.md`): one row per project core grouped from the last scan
/// (`FfiProject`), with what is ticked, shown, summed and said about each. Pure, so the checks can test it: `ProjectsState` reads the
/// engine and the clean state, the page only draws what is here. A tick is per output folder (the clean candidate), so a row is
/// on, mixed or off; every figure adds up ticked folders, so the button's figure is what its Clean takes.
enum ProjectsModel {
    /// The page's filter chips (D2): every project, or the sleeping ones.
    enum Filter: Equatable, CaseIterable {
        case all, sleeping
    }

    /// The row's state dot (D7): sleeping green, active blue, unproven or uncommitted orange, kept red.
    enum Mark: Equatable {
        case sleeping, active, unproven, kept
    }

    enum Tick: Equatable {
        case on, mixed, off
        /// Nothing in the row can be cleaned (all of it kept, and no worktree that can go).
        case disabled
    }

    struct Row: Equatable, Identifiable {
        let id: String
        let name: String
        /// `~/path · output folders`, or the reason it is kept.
        let detail: String
        /// `detail` with nothing in it that was true only during the scan, for the list kept after a quit.
        let keptDetail: String
        let when: String
        let mark: Mark
        /// The kinds of the cleanable folders: `node_modules, .next`.
        let kinds: String
        /// What the row's tick takes: its cleanable folders, never a worktree.
        let bytes: UInt64
        /// The ticked part of `bytes`, for a partly ticked row's `1.2 of 3.2 GB` on the board's sheet.
        let tickedBytes: UInt64
        /// Over the cleanable folders.
        let tick: Tick
        /// The clean candidates the row's tick takes or leaves: its cleanable folders.
        let candidateIDs: [String]
        /// Every worktree of the project, locked ones too, largest first (unmeasured last).
        let worktrees: [WorktreeRow]
        let sleeping: Bool
    }

    /// An agent worktree under its project (D12): a whole folder with code, ticked only by itself, never when locked.
    struct WorktreeRow: Equatable, Identifiable {
        /// The worktree's folder.
        let id: String
        /// The root of the project it sits under.
        let project: String
        /// The repo's name as core lists it.
        let repo: String
        /// The branch, `(detached) <sha>`, or a tool-managed worktree's path (`AgentWorktreesCopy.title`).
        let title: String
        let tool: AgentTool?
        /// The app's status words (`AgentWorktreesCopy.status`).
        let status: String
        /// Why it cannot be ticked, for the lock's hover; nil when it can (`AgentWorktreesCopy.reason`).
        let lockReason: String?
        /// nil until measured, and for good when core could not measure it (`unmeasurable`).
        let bytes: UInt64?
        /// Only Merged and Last change can be ticked.
        let locked: Bool
        /// Sizing finished and core could not measure it: the view shows a quiet dash, and the move waits while it is ticked.
        let unmeasurable: Bool
        let ticked: Bool
    }

    /// One listed worktree with its repo's name, as `AgentWorktreesState` holds it.
    struct Attached: Equatable {
        let repo: String
        let row: AgentWorktreeRow
        /// The size read has ended and gave this worktree none.
        var unmeasurable = false
    }

    struct Totals: Equatable {
        /// Projects with build output ticked, of the projects that have build output to clean.
        var pickedProjects = 0
        var cleanableProjects = 0
        /// Ticked build output plus ticked worktrees: the hero's and the sidebar's figure. Each has its own button.
        var pickedBytes: UInt64 = 0
        var pickedOutputBytes: UInt64 = 0
        var pickedWorktrees = 0
        var pickedWorktreeBytes: UInt64 = 0
        /// A ticked worktree has no size yet: the move waits until it is measured, as the Agents card does.
        var unmeasuredWorktrees = false
        /// A ticked worktree core could not measure: the move waits until it is unticked.
        var unmeasurableWorktrees = false
        /// What stays: cleanable output and unlocked worktrees not ticked.
        var staysBytes: UInt64 = 0
        var sleepingProjects = 0
        var allProjects = 0
    }

    /// Cleanable folders of a project: a candidate, not kept.
    static func cleanable(_ project: FfiProject) -> [FfiProjectOutput] {
        project.outputs.filter { $0.candidateId != nil && $0.keptReason == nil }
    }

    /// What a scan ticks for the user (D5): a proven sleeping project's folders, never one a running process holds or one core
    /// never ticks (`unticked`: `whyUnticked` says why). A project
    /// outside git, with git unable to answer, active, or kept is ticked by hand. No scan ticks a worktree.
    static func initialTicks(_ projects: [FfiProject]) -> Set<String> {
        var ids = Set<String>()
        for project in projects where project.sleeping && project.activityProven {
            for output in cleanable(project) where output.inUseBy == nil && output.unticked == nil { output.candidateId.map { _ = ids.insert($0) } }
        }
        return ids
    }

    // MARK: Worktrees under their projects

    /// Each listed worktree under the project at its repo's root, by project root. A repo's git directory is its main checkout's `.git`
    /// (core's common dir), so it belongs to the project whose standardised root is that checkout: a monorepo whose project sits at the
    /// repo root matches, a package deeper in it does not, and a repo at the home folder (dotfiles) captures nothing. A flagged linked
    /// worktree (`linkedWorktree`) owns no repo. A repo with worktrees but no project at its root (no build output there, a bare repo)
    /// is not shown, so its worktrees cannot be reached from this page (spec Inferred: not decided). `sized`: the size read has ended,
    /// so a worktree still without a size is unmeasurable.
    static func attach(_ groups: [AgentWorktreeGroup], to projects: [FfiProject], sized: Bool = false) -> [String: [Attached]] {
        var owners: [String: FfiProject] = [:]
        for project in projects where !project.linkedWorktree {
            let root = normalized(project.root)
            if owners[root] == nil { owners[root] = project }
        }
        var attached: [String: [Attached]] = [:]
        for group in groups {
            let gitDir = normalized(group.id)
            guard gitDir.hasSuffix("/.git"), let owner = owners[String(gitDir.dropLast("/.git".count))] else { continue }
            attached[owner.root, default: []] += group.rows.map { Attached(repo: group.name, row: $0, unmeasurable: sized && $0.bytes == nil) }
        }
        return attached
    }

    private static func normalized(_ path: String) -> String {
        URL(fileURLWithPath: path).standardizedFileURL.path
    }

    /// The projects the page shows (B1): every project, except a flagged linked worktree whose folder is a worktree row shown here that
    /// can be ticked and has a size; that row's size holds its output, so it is not a second row and no figure counts it twice. A
    /// flagged project whose worktree is locked, unmeasured, unlisted or unmatched stays a row, so its output can still be cleaned.
    static func visible(_ projects: [FfiProject], attached: [String: [Attached]]) -> [FfiProject] {
        let covering = Set(attached.values.joined().filter { !$0.row.locked && $0.row.bytes != nil }.map { normalized($0.row.id) })
        guard !covering.isEmpty else { return projects }
        return projects.filter { !$0.linkedWorktree || !covering.contains(normalized($0.root)) }
    }

    /// The worktrees of a project that can be ticked (by hand): not locked.
    static func unlocked(_ attached: [Attached]) -> [Attached] { attached.filter { !$0.row.locked } }

    static func worktreeRows(_ attached: [Attached], project: String, ticked: Set<String>) -> [WorktreeRow] {
        let rows = attached.enumerated().map { index, item in
            (index, WorktreeRow(id: item.row.id, project: project, repo: item.repo, title: item.row.title, tool: item.row.tool,
                                status: item.row.statusText, lockReason: item.row.lockReason, bytes: item.row.bytes,
                                locked: item.row.locked, unmeasurable: item.unmeasurable,
                                ticked: !item.row.locked && ticked.contains(item.row.id)))
        }
        return rows.sorted { a, b in
            switch (a.1.bytes, b.1.bytes) {
            case let (x?, y?) where x != y: x > y
            case (_?, nil): true
            case (nil, _?): false
            default: a.0 < b.0
            }
        }.map(\.1)
    }

    // MARK: Ticks and figures

    static func mark(_ project: FfiProject) -> Mark {
        if cleanable(project).isEmpty, !project.outputs.isEmpty { return .kept }
        if project.activitySource == .uncommitted || !project.activityProven { return .unproven }
        return project.sleeping ? .sleeping : .active
    }

    /// On, mixed or off over the cleanable folders; disabled when there are none. A project's tick never takes a worktree: those are whole
    /// folders with code, and its closed row hides them (spec 2026-12-25-projects-worktree-safety).
    static func tick(_ project: FfiProject, ticked: Set<String>) -> Tick {
        let folders = cleanable(project).compactMap(\.candidateId)
        guard !folders.isEmpty else { return .disabled }
        let on = folders.filter(ticked.contains).count
        return on == folders.count ? .on : on == 0 ? .off : .mixed
    }

    /// `projects` without the outputs whose candidates are `gone`; a project left with no output goes too, unless one of `groups` has a
    /// worktree under it that can be ticked: a Clean never takes a ticked worktree's row away.
    static func without(_ gone: Set<String>, in projects: [FfiProject], worktrees groups: [AgentWorktreeGroup] = []) -> [FfiProject] {
        guard !gone.isEmpty else { return projects }
        return projects.compactMap { project in
            let left = project.outputs.filter { $0.candidateId.map { !gone.contains($0) } ?? true }
            guard left.count != project.outputs.count else { return project }
            if left.isEmpty {
                let attached = attach(groups, to: [project])[project.root] ?? []
                guard !unlocked(attached).isEmpty else { return nil }
            }
            var kept = project
            kept.outputs = left
            kept.totalBytes = left.filter { $0.candidateId != nil }.reduce(UInt64(0)) { $0 + $1.sizeBytes }
            return kept
        }
    }

    /// What a project row's tick takes: its cleanable folders.
    static func takes(_ project: FfiProject) -> UInt64 { cleanable(project).reduce(UInt64(0)) { $0 + $1.sizeBytes } }

    /// The part of `takes` that is ticked now.
    static func tickedTakes(_ project: FfiProject, ticked: Set<String>) -> UInt64 {
        cleanable(project).filter { $0.candidateId.map(ticked.contains) ?? false }.reduce(UInt64(0)) { $0 + $1.sizeBytes }
    }

    /// The rows, largest first by what each row's tick takes (core's order breaks a tie).
    static func rows(_ projects: [FfiProject], ticked: Set<String>, filter: Filter, worktrees: [String: [Attached]] = [:],
                     tickedWorktrees: Set<String> = [], home: String = NSHomeDirectory(), now: Date = Date()) -> [Row] {
        let shown = projects.filter { filter == .all || $0.sleeping }
        var rows: [Row] = []
        for project in shown {
            let attached = worktrees[project.root] ?? []
            rows.append(Row(id: project.root, name: project.name, detail: detail(project, home: home),
                            keptDetail: detail(project, home: home, lasting: true), when: whenText(project, now: now),
                            mark: mark(project), kinds: kinds(project), bytes: takes(project),
                            tickedBytes: tickedTakes(project, ticked: ticked), tick: tick(project, ticked: ticked),
                            candidateIDs: cleanable(project).compactMap(\.candidateId),
                            worktrees: worktreeRows(attached, project: project.root, ticked: tickedWorktrees), sleeping: project.sleeping))
        }
        let order = Dictionary(rows.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        return rows.sorted { a, b in a.bytes != b.bytes ? a.bytes > b.bytes : (order[a.id] ?? 0) < (order[b.id] ?? 0) }
    }

    static func totals(_ projects: [FfiProject], ticked: Set<String>, worktrees: [String: [Attached]] = [:],
                       tickedWorktrees: Set<String> = []) -> Totals {
        var totals = Totals(sleepingProjects: projects.filter(\.sleeping).count, allProjects: projects.count)
        for project in projects {
            let outputs = cleanable(project)
            if !outputs.isEmpty {
                totals.cleanableProjects += 1
                let on = outputs.filter { $0.candidateId.map(ticked.contains) ?? false }
                if !on.isEmpty { totals.pickedProjects += 1 }
                let picked = on.reduce(UInt64(0)) { $0 + $1.sizeBytes }
                totals.pickedOutputBytes += picked
                totals.staysBytes += outputs.reduce(UInt64(0)) { $0 + $1.sizeBytes } - picked
            }
            for item in unlocked(worktrees[project.root] ?? []) {
                if tickedWorktrees.contains(item.row.id) {
                    totals.pickedWorktrees += 1
                    if let bytes = item.row.bytes { totals.pickedWorktreeBytes += bytes }
                    else if item.unmeasurable { totals.unmeasurableWorktrees = true }
                    else { totals.unmeasuredWorktrees = true }
                } else {
                    totals.staysBytes += item.row.bytes ?? 0
                }
            }
        }
        totals.pickedBytes = totals.pickedOutputBytes + totals.pickedWorktreeBytes
        return totals
    }

    /// Projects the filter hides that hold a tick (folders or worktrees): the status line counts them, so Clean never takes what the
    /// list does not show unsaid.
    static func hiddenPicks(_ projects: [FfiProject], ticked: Set<String>, filter: Filter, worktrees: [String: [Attached]] = [:],
                            tickedWorktrees: Set<String> = []) -> Int {
        hidden(projects, filter: filter).filter { project in
            let state = tick(project, ticked: ticked)
            let holdsWorktree = unlocked(worktrees[project.root] ?? []).contains { tickedWorktrees.contains($0.row.id) }
            return state == .on || state == .mixed || holdsWorktree
        }.count
    }

    /// The ticked worktrees under projects the filter hides.
    static func hiddenWorktreePicks(_ projects: [FfiProject], filter: Filter, worktrees: [String: [Attached]],
                                    tickedWorktrees: Set<String>) -> Int {
        hidden(projects, filter: filter).reduce(0) { sum, project in
            sum + unlocked(worktrees[project.root] ?? []).filter { tickedWorktrees.contains($0.row.id) }.count
        }
    }

    /// The projects a filter leaves out of the list.
    static func hidden(_ projects: [FfiProject], filter: Filter) -> [FfiProject] {
        filter == .sleeping ? projects.filter { !$0.sleeping } : []
    }

    // MARK: Ecosystem tile and detail

    /// The ecosystem of a project's largest cleanable output; its row tile takes the glyph and tone (spec D6, DESIGN.md: each category
    /// keeps its own tone).
    enum Eco: Equatable {
        case js, rust, apple, python, gradle, other

        var symbol: String {
            switch self {
            case .js: "shippingbox.fill"
            case .rust, .apple, .gradle: "hammer.fill"
            case .python, .other: "folder.fill"
            }
        }

        var tone: Color {
            switch self {
            case .js: Theme.Look.CategoryTone.indigo
            case .rust: Theme.Look.CategoryTone.amberBrown
            case .apple: Theme.Look.CategoryTone.violet
            case .python: Theme.Look.CategoryTone.teal
            case .gradle: Theme.Look.CategoryTone.cyan
            case .other: Theme.Look.CategoryTone.slate
            }
        }
    }

    static func eco(of kind: String) -> Eco {
        func has(_ names: [String]) -> Bool { names.contains { kind.contains($0) } }
        if has(["node_modules", ".next", "dist", ".turbo", ".nuxt", ".svelte-kit"]) { return .js }
        if has(["target"]) { return .rust }
        if has(["Pods", ".build", "DerivedData"]) { return .apple }
        if has([".venv", "__pycache__", "venv"]) { return .python }
        if has(["build"]) { return .gradle }
        return .other
    }

    static func eco(_ project: FfiProject) -> Eco {
        let largest = (cleanable(project).max { $0.sizeBytes < $1.sizeBytes } ?? project.outputs.first)?.kind ?? ""
        return eco(of: largest)
    }

    /// What a folder's removal costs, as one line (detail modal): how it comes back.
    static func comesBack(_ kind: String) -> String {
        if kind.contains("node_modules") { return "comes back with npm install" }
        if kind == "target" || kind.hasSuffix("/target") || kind.contains("target/") { return "comes back with cargo build" }
        if kind.contains(".next") { return "comes back with next build" }
        if kind.contains("Pods") { return "comes back with pod install" }
        if kind.contains(".venv") || kind == "venv" { return "comes back with pip install" }
        if kind.contains("__pycache__") { return "Python writes it again on the next run" }
        if kind.contains("DerivedData") { return "Xcode builds it again" }
        return "a build brings it back"
    }

    /// Why no scan ticks a folder, in place of how it comes back, which would not be true of it.
    static func whyUnticked(_ reason: FfiUntickedReason) -> String {
        switch reason {
        case .editedInside: "Files changed after install"
        case .hardToRestore: "Slow or hard to get back"
        case .jobMayNeedIt: "A background job or command may use it"
        }
    }

    /// One folder of a project in the detail modal: ticked by itself, or kept (no tick).
    struct Folder: Equatable, Identifiable {
        let id: String
        let kind: String
        let path: String
        let bytes: UInt64
        /// nil for a kept folder.
        let candidateID: String?
        let ticked: Bool
        /// What its removal costs, or why it is kept, held or left to the person.
        let note: String
        /// The note says why no scan ticks it (`whyUnticked`).
        var leftToYou = false
    }

    static func folders(_ project: FfiProject, ticked: Set<String>, home: String = NSHomeDirectory()) -> [Folder] {
        project.outputs.map { output in
            let note = output.keptReason.map { "Kept: \($0)" } ?? output.inUseBy.map { "In use by \($0)" }
                ?? output.unticked.map(whyUnticked) ?? comesBack(output.kind)
            return Folder(id: output.path, kind: output.kind, path: abbreviate(output.path, home: home), bytes: output.sizeBytes,
                          candidateID: output.keptReason == nil ? output.candidateId : nil,
                          ticked: output.candidateId.map(ticked.contains) ?? false, note: note,
                          leftToYou: output.keptReason == nil && output.inUseBy == nil && output.unticked != nil)
        }
    }

    // MARK: Words

    /// What a project with nothing to list says, on the page's hub and the board's sheet.
    enum Hub {
        /// Agent worktrees are named only while the sheet lists them (`AgentWorktreesSwitch`): a release build does not.
        static var idleTitle: String { "Find your projects' build output" + (AgentWorktreesSwitch.isOn ? " and agent worktrees" : "") }
        static var idleText: String { "Checks your project folders for \(places("and")). Nothing is removed until you clean." }
        static let scanningTitle = "Scanning your projects…"
        static let failedTitle = "Could not read your projects"
        static let emptyTitle = "No projects found"
        static var emptyText: String { "Nothing in \(places("or")) was found." }
        static let startScan = "Scan"
        static let scanAgain = "Scan Again"
        static let noneSleeping = "No sleeping projects"
        static let filterNote = "Sleeping: untouched for 90 days or more"

        /// What a scan looks at, the last place after `joiner`.
        private static func places(_ joiner: String) -> String {
            let names = ["node_modules", "target", ".next", "Pods", "build folders", "virtualenvs"] + (AgentWorktreesSwitch.isOn ? ["agent worktrees"] : [])
            return "\(names.dropLast().joined(separator: ", ")) \(joiner) \(names[names.count - 1])"
        }
    }

    /// What a project's detail says about its activity.
    static func lastActivity(_ project: FfiProject, now: Date) -> String {
        let when = whenText(project, now: now)
        if when == "Uncommitted" { return "Has uncommitted changes, so it counts as active." }
        return project.lastActivityAt == nil ? "No activity could be read." : "Last touched \(when.lowercased())."
    }

    /// One folder's line in a project's detail: what brings it back, after its place in the project when that is not just its name
    /// (`packages/web/node_modules`), since the project's row already names its path.
    static func folderLine(_ folder: Folder, in project: FfiProject) -> String {
        let inside = folder.id.hasPrefix(project.root + "/") ? String(folder.id.dropFirst(project.root.count + 1)) : folder.path
        return [inside == folder.kind ? nil : inside, folder.note].compactMap { $0 }.joined(separator: " · ")
    }

    /// `~/Code/app · node_modules, .next`, or `~/Code/app · Kept: git tracks files inside it`; `not in git` when core could not prove
    /// the activity; `in use by <app>` for a folder a process held at the scan.
    /// `lasting` leaves out what a process held, which is true only at the scan (`KeptList`).
    static func detail(_ project: FfiProject, home: String, lasting: Bool = false) -> String {
        let path = abbreviate(project.root, home: home)
        let outputs = cleanable(project)
        if project.outputs.isEmpty { return "\(path) · No build folders left" }
        if outputs.isEmpty, let reason = project.outputs.compactMap(\.keptReason).first { return "\(path) · Kept: \(reason)" }
        let kept = project.outputs.contains { $0.keptReason != nil } ? " · Some output is kept" : ""
        let git = !project.activityProven && project.activitySource == .manifest ? " · not in git" : ""
        return "\(path) · \(kinds(project, lasting: lasting))\(git)\(kept)"
    }

    /// `node_modules, .next`, each kind once, with `in use by <app>` for a folder a process held at the scan.
    static func kinds(_ project: FfiProject, lasting: Bool = false) -> String {
        var kinds: [String] = []
        for output in cleanable(project) {
            let held = lasting ? "" : output.inUseBy.map { ", in use by \($0)" } ?? ""
            let name = output.kind + held
            if !kinds.contains(name) { kinds.append(name) }
        }
        return kinds.joined(separator: ", ")
    }

    static func abbreviate(_ path: String, home: String) -> String {
        guard !home.isEmpty, path == home || path.hasPrefix(home + "/") else { return path }
        return "~" + path.dropFirst(home.count)
    }

    /// The last-touched column: `Uncommitted`, `Unknown` when nothing could be read, else how long ago, as the mock wrote it.
    static func whenText(_ project: FfiProject, now: Date) -> String {
        if project.activitySource == .uncommitted { return "Uncommitted" }
        guard let at = project.lastActivityAt else { return "Unknown" }
        return age(days: max(0, Int(now.timeIntervalSince(Date(timeIntervalSince1970: TimeInterval(at))) / 86_400)))
    }

    static func age(days: Int) -> String {
        switch days {
        case 0: "Today"
        case 1: "Yesterday"
        case 2..<14: "\(days) days ago"
        case 14..<60: "\(Int((Double(days) / 7).rounded())) weeks ago"
        case 60..<345: "\(Int((Double(days) / 30).rounded())) months ago"
        default: max(1, Int((Double(days) / 365).rounded())) == 1 ? "1 year ago" : "\(Int((Double(days) / 365).rounded())) years ago"
        }
    }

    /// The tooltip of a row's dot, and its accessibility label.
    static func markName(_ mark: Mark) -> String {
        switch mark {
        case .sleeping: "Sleeping"
        case .active: "Active"
        case .unproven: "Not checked"
        case .kept: "Kept"
        }
    }
}
