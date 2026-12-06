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
        /// Nothing in the row can be cleaned (all of it kept).
        case disabled
    }

    struct Row: Equatable, Identifiable {
        let id: String
        let name: String
        /// `~/path · output folders`, or the reason it is kept.
        let detail: String
        let when: String
        let mark: Mark
        let bytes: UInt64
        let tick: Tick
        /// The clean candidates a click on the row ticks or unticks: its cleanable folders.
        let candidateIDs: [String]
        let sleeping: Bool
    }

    struct Totals: Equatable {
        /// Projects with something ticked, of the projects that have something to clean.
        var pickedProjects = 0
        var cleanableProjects = 0
        var pickedBytes: UInt64 = 0
        /// What Clean leaves: cleanable output not ticked.
        var staysBytes: UInt64 = 0
        var sleepingProjects = 0
        var allProjects = 0
    }

    /// Cleanable folders of a project: a candidate, not kept.
    static func cleanable(_ project: FfiProject) -> [FfiProjectOutput] {
        project.outputs.filter { $0.candidateId != nil && $0.keptReason == nil }
    }

    /// What a scan ticks for the user (D5): a proven sleeping project's folders, never one a running process holds. A project
    /// outside git, with git unable to answer, active, or kept is ticked by hand.
    static func initialTicks(_ projects: [FfiProject]) -> Set<String> {
        var ids = Set<String>()
        for project in projects where project.sleeping && project.activityProven {
            for output in cleanable(project) where output.inUseBy == nil { output.candidateId.map { _ = ids.insert($0) } }
        }
        return ids
    }

    static func mark(_ project: FfiProject) -> Mark {
        if cleanable(project).isEmpty { return .kept }
        if project.activitySource == .uncommitted || !project.activityProven { return .unproven }
        return project.sleeping ? .sleeping : .active
    }

    static func tick(_ project: FfiProject, ticked: Set<String>) -> Tick {
        let ids = cleanable(project).compactMap(\.candidateId)
        guard !ids.isEmpty else { return .disabled }
        let on = ids.filter(ticked.contains).count
        return on == ids.count ? .on : on == 0 ? .off : .mixed
    }

    static func rows(_ projects: [FfiProject], ticked: Set<String>, filter: Filter, home: String = NSHomeDirectory(),
                     now: Date = Date()) -> [Row] {
        projects
            .filter { filter == .all || $0.sleeping }
            .map { project in
                Row(id: project.root, name: project.name, detail: detail(project, home: home), when: whenText(project, now: now),
                    mark: mark(project), bytes: project.totalBytes, tick: tick(project, ticked: ticked),
                    candidateIDs: cleanable(project).compactMap(\.candidateId), sleeping: project.sleeping)
            }
    }

    static func totals(_ projects: [FfiProject], ticked: Set<String>) -> Totals {
        var totals = Totals(sleepingProjects: projects.filter(\.sleeping).count, allProjects: projects.count)
        for project in projects {
            let outputs = cleanable(project)
            guard !outputs.isEmpty else { continue }
            totals.cleanableProjects += 1
            let on = outputs.filter { $0.candidateId.map(ticked.contains) ?? false }
            if !on.isEmpty { totals.pickedProjects += 1 }
            let picked = on.reduce(UInt64(0)) { $0 + $1.sizeBytes }
            totals.pickedBytes += picked
            totals.staysBytes += outputs.reduce(UInt64(0)) { $0 + $1.sizeBytes } - picked
        }
        return totals
    }

    /// Every cleanable candidate ID in `projects`, the ticks a hidden filter keeps are among them (`hiddenPicks`).
    static func hiddenPicks(_ projects: [FfiProject], ticked: Set<String>, filter: Filter) -> Int {
        guard filter == .sleeping else { return 0 }
        return projects.filter { !$0.sleeping && tick($0, ticked: ticked) != .off && tick($0, ticked: ticked) != .disabled }.count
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
            case .js: Color(hex: 0x3F6FE0)
            case .rust: Color(hex: 0xB8742A)
            case .apple: Color(hex: 0x5B63D3)
            case .python: Color(hex: 0x1F8F7A)
            case .gradle: Color(hex: 0x2A9DB3)
            case .other: Color(hex: 0x6E7687)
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

    /// One folder of a project in the detail modal: ticked by itself, or kept (no tick).
    struct Folder: Equatable, Identifiable {
        let id: String
        let kind: String
        let path: String
        let bytes: UInt64
        /// nil for a kept folder.
        let candidateID: String?
        let ticked: Bool
        let note: String
    }

    static func folders(_ project: FfiProject, ticked: Set<String>, home: String = NSHomeDirectory()) -> [Folder] {
        project.outputs.map { output in
            let note = output.keptReason.map { "Kept: \($0)" } ?? output.inUseBy.map { "In use by \($0)" } ?? comesBack(output.kind)
            return Folder(id: output.path, kind: output.kind, path: abbreviate(output.path, home: home), bytes: output.sizeBytes,
                          candidateID: output.keptReason == nil ? output.candidateId : nil,
                          ticked: output.candidateId.map(ticked.contains) ?? false, note: note)
        }
    }

    // MARK: Words

    /// `~/Code/app · node_modules, .next`, or `~/Code/app · Kept: git tracks files inside it`; `not in git` when core could not prove
    /// the activity; `in use by <app>` for a folder a process held at the scan.
    static func detail(_ project: FfiProject, home: String) -> String {
        let path = abbreviate(project.root, home: home)
        let outputs = cleanable(project)
        if outputs.isEmpty, let reason = project.outputs.compactMap(\.keptReason).first { return "\(path) · Kept: \(reason)" }
        var kinds: [String] = []
        for output in outputs {
            let held = output.inUseBy.map { ", in use by \($0)" } ?? ""
            let name = output.kind + held
            if !kinds.contains(name) { kinds.append(name) }
        }
        let kept = project.outputs.contains { $0.keptReason != nil } ? " · Some output is kept" : ""
        let git = !project.activityProven && project.activitySource == .manifest ? " · not in git" : ""
        return "\(path) · \(kinds.joined(separator: ", "))\(git)\(kept)"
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
