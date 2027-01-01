import Foundation
import TinyEngine

// What the board's Docker sheet says (spec 2026-12-13-widget-board, track B; D90 to D94, D106, D108, D111, D117 to D119, D200; renders
// "TinySift — Docker Sheet", "— Done" and "— Not running"), from `DockerState` and `DockerModel`. Logic only: every figure and sentence
// is the Docker page's, and nothing here removes anything (`BoardDockerSheetView` removes through `DockerState.requestClean`).
//
// Public API
//   BoardDockerSheet.make(docker:now:)     the header's caption, then either the list (card, result line, groups, footer) or a message
//   BoardDockerSheet.iconBundleID(_:)      the app whose icon stands for Docker on the tile and in the sheet; nil draws the symbol
//   BoardDockerSheet.openableBundleID(_:)  the app `Open <runtime>` opens; nil for a runtime with no app of its own

@MainActor struct BoardDockerSheet: Equatable {
    static let title = AppState.Screen.docker.title
    static let nothingSelected = "Nothing selected"
    static let scanAgain = "Scan Again"

    /// A kind lists ten objects before `Show N more` (D108).
    static let rowLimit = 10

    enum Body: Equatable {
        case list(List)
        case message(Message)
    }

    /// The header's line under the title: the runtime and the scan's age, or what the page's status says before there is a list.
    let caption: String
    let body: Body

    static func make(docker: DockerState, now: Date) -> BoardDockerSheet {
        if let report = docker.report, !DockerModel.isEmpty(report) || docker.done != nil {
            return BoardDockerSheet(caption: caption(docker, now: now), body: .list(list(docker, report: report)))
        }
        return BoardDockerSheet(caption: caption(docker, now: now), body: .message(message(docker.phase)))
    }

    static func caption(_ docker: DockerState, now: Date) -> String {
        switch docker.phase {
        case .idle: return BoardTools.notScannedYet
        case .scanning: return docker.report.map { scanned($0, docker, now: now) } ?? "scanning…"
        case .failed: return "scan failed"
        case .ready(let report): return scanned(report, docker, now: now)
        case .unavailable(let scan):
            // The body's title says what is wrong; the caption names the runtime alone where there is one (D119).
            if case .notRunning(let runtime, _, _) = scan { return DockerModel.runtimeName(runtime) }
            return ""
        }
    }

    private static func scanned(_ report: FfiDockerReport, _ docker: DockerState, now: Date) -> String {
        let runtime = DockerModel.runtimeName(report.runtime)
        guard let at = docker.scannedAt else { return runtime }
        return "\(runtime) · scanned \(CleanLastScan.age(of: at, at: now))"
    }

    /// What Docker holds now: the scan's total, less what a removal freed. An image's layers can stay in the build cache, so the rows that
    /// left the list do not tell; they stand in only when the size after could not be read. The tile and the card read this one figure.
    static func held(_ docker: DockerState, report: FfiDockerReport) -> UInt64 {
        let total = DockerModel.total(report)
        guard let done = docker.done else { return total }
        if let freed = done.freed { return total > freed ? total - freed : 0 }
        return DockerModel.bytes(docker.rows.filter { !DockerModel.isGone($0, removed: docker.removed) })
    }

    /// The Docker tile's standing: the sheet's words and its card's figure (`held`).
    static func tile(_ docker: DockerState) -> BoardTools.Docker {
        switch docker.phase {
        case .idle: .idle
        case .scanning: .scanning
        case .failed: .failed
        case .ready(let report): .found(held(docker, report: report), runtime: DockerModel.runtimeName(report.runtime))
        case .unavailable(let scan): .unavailable(words(of: scan))
        }
    }

    // MARK: No list

    /// The body of a sheet with no list: the page's hub words.
    struct Message: Equatable {
        let title: String
        let text: String
        var spinning = false
        /// The one blue button of a sheet never scanned (D94); every other state offers Scan Again, and a scan under way offers nothing.
        var button: Button?
        /// The runtime that is not running, for `Open <runtime>` (D119) and its icon.
        var runtime: FfiDockerRuntime?
        /// What that runtime's disk takes on this Mac, read from its file while the engine is off.
        var disk: Disk?
        /// The other runtimes with a disk on this Mac.
        var others: [Other] = []

        struct Disk: Equatable {
            let figure: String
            let caption: String
        }

        struct Other: Equatable, Identifiable {
            let id: Int
            let name: String
            let detail: String
            let words: String
            let size: String
        }

        enum Button: Equatable { case scan, scanAgain }
    }

    static func message(_ phase: DockerState.Phase) -> Message {
        switch phase {
        case .idle:
            return Message(title: "See what Docker holds", text: "Lists images, containers, volumes and build cache. Nothing is removed until you ask.",
                           button: .scan)
        case .scanning:
            return Message(title: "Scanning Docker…", text: "A sleeping engine takes a few seconds to wake.", spinning: true)
        case .failed(let message):
            return Message(title: "Docker could not be read", text: message, button: .scanAgain)
        case .ready:
            return Message(title: "Docker holds nothing on this Mac", text: "No image, container, volume or build cache.", button: .scanAgain)
        case .unavailable(let scan):
            let title = words(of: scan)
            switch scan {
            case .notInstalled(let disk):
                return Message(title: title, text: disk.map { "A Docker disk of \(CleanFigure.sizeText($0)) is still on this Mac." }
                               ?? "No docker command was found.", button: .scanAgain)
            case .notRunning(let runtime, let disk, let others):
                let start = openableBundleID(runtime) == nil ? "Start it" : "Open it"
                return Message(title: title, text: disk == nil ? "TinySift reads Docker through its engine. Start it, then scan again."
                               : "\(start) to see what can go.", button: .scanAgain, runtime: runtime,
                               disk: disk.map { Message.Disk(figure: CleanFigure.sizeText($0), caption: "used by \(DockerModel.runtimeName(runtime)) on this Mac") },
                               others: others.enumerated().map { other($0.offset, $0.element) })
            case .remote:
                return Message(title: title, text: "Nothing was read or changed.", button: .scanAgain)
            case .error(let reason):
                return Message(title: title, text: reason, button: .scanAgain)
            case .ready:
                return Message(title: title, text: "", button: .scanAgain)
            }
        }
    }

    private static func other(_ index: Int, _ disk: FfiDockerDisk) -> Message.Other {
        var detail = ""
        if case .colima(let profile) = disk.runtime, profile != "default" { detail = profile }
        return Message.Other(id: index, name: DockerModel.runtimeName(disk.runtime), detail: detail,
                             words: "Also on this Mac · \(disk.running ? "running" : "not running")", size: CleanFigure.sizeText(disk.bytes))
    }

    /// The page's title for a scan with no list (`LookDockerPage.title`, which is a view's and not compiled into the checks).
    static func words(of scan: FfiDockerScan) -> String {
        switch scan {
        case .ready: ""
        case .notInstalled: "Docker isn’t on this Mac"
        case .notRunning(let runtime, _, _): "\(DockerModel.runtimeName(runtime)) isn’t running"
        case .remote(let host): "Docker points at \(host), not this Mac"
        case .error: "Docker could not be read"
        }
    }

    // MARK: The list

    struct List: Equatable {
        let summary: Summary
        /// What a removal under way or just ended says (D92); nil before one.
        let result: Result?
        /// A refusal or failure from the last request, in words.
        let problem: String?
        let groups: [Group]
        let footer: Footer
    }

    struct Summary: Equatable {
        let lead: String
        let figure: String
        let legend: String
        let share: Double
        let showsBar: Bool
        /// The runtime's disk on this Mac, until a removal moves it to the result line (D106).
        let disk: String?
        var spoken: String { [lead, figure, legend, disk].compactMap { $0 }.joined(separator: ", ") }
    }

    struct Result: Equatable {
        let mark: BoardToolMark
        let title: String
        var detail: String?
        /// Stop, while the removal runs: true once it was pressed.
        var stopping: Bool?
    }

    struct Group: Equatable, Identifiable {
        let kind: DockerModel.Kind
        let count: String?
        let figure: String
        /// The kind's tick-all; nil where there is none (volumes, nothing tickable, a locked list).
        let tick: SmartCleanCard.Mark?
        let rows: [Row]
        /// Images only: the heading over the ones no container uses and nothing pulled or built for 30 days; nil with none listed.
        var old: Old?
        var id: Int { kind.rawValue }
        /// Volumes' line carries the white warning triangle (D118).
        var warns: Bool { kind == .volumes }
    }

    struct Old: Equatable {
        static let title = "Old and unused"
        /// The heading over the images that are left; `Other images` where the engine does not date one of them.
        let rest: String
        /// `2 · 3.9 GB`.
        let note: String
        /// `Select All`, or `Deselect All` once all are ticked; nil on a locked list.
        let button: String?
    }

    struct Row: Equatable, Identifiable {
        enum Control: Equatable {
            case tick(on: Bool, locked: Bool)
            case mark(BoardToolRowMark)
            /// A row that only informs, or an unticked box of a locked list.
            case none
        }

        let id: String
        let name: String
        let detail: String
        let words: String
        let size: String
        let bytes: UInt64
        let sized: Bool
        let ticked: Bool
        let control: Control
        /// One of the engine's images, containers or volumes, which `Show N more` counts; an aggregate row (untagged images, shared
        /// layers, build cache) always shows.
        let counted: Bool
        let old: Bool
        /// `Can’t undo`, on a volume that can be ticked.
        let badge: String?
    }

    static func list(_ docker: DockerState, report: FfiDockerReport) -> List {
        let rows = docker.rows
        let picked = DockerModel.picked(rows, ticks: docker.ticks)
        let removed = docker.removed
        // After a removal the rows that went leave the list (D117); while it runs they say `Removed` in place.
        let listed = docker.done == nil ? rows : rows.filter { !DockerModel.isGone($0, removed: removed) }
        let groups = DockerModel.Kind.allCases.compactMap { kind -> Group? in
            // Untagged images lead the sheet's Images (D200); the page keeps its own order.
            let ofKind = listed.filter { $0.kind == kind }
            let own = ofKind.filter { $0.id == DockerModel.untaggedID } + ofKind.filter(\.old)
                + ofKind.filter { $0.id != DockerModel.untaggedID && !$0.old }
            guard !own.isEmpty else { return nil }
            let open = own.filter { $0.lock == nil }
            let ticked = open.filter { docker.ticks.contains($0.id) }.count
            let tick: SmartCleanCard.Mark? = kind == .volumes || open.isEmpty || docker.frozen ? nil
                : ticked == 0 ? .off : ticked == open.count ? .on : .mixed
            // The cache's records are not things a person knows; its rows are.
            let count = kind == .cache ? "\(own.count)" : "\(DockerModel.count(kind, in: report, removed: docker.done == nil ? [] : removed))"
            return Group(kind: kind, count: count, figure: CleanFigure.sizeText(DockerModel.bytes(own)), tick: tick,
                         rows: own.map { row($0, docker: docker) }, old: old(own, docker: docker))
        }
        return List(summary: summary(docker, report: report, listed: listed, picked: picked), result: result(docker, rows: rows, picked: picked),
                    problem: docker.problem, groups: groups, footer: footer(docker, rows: rows, picked: picked))
    }

    private static func old(_ images: [DockerModel.Row], docker: DockerState) -> Old? {
        let rows = images.filter(\.old)
        guard !rows.isEmpty else { return nil }
        let dated = images.filter { $0.id.hasPrefix("i:") && !$0.old }.allSatisfy(\.recent)
        let all = rows.allSatisfy { docker.ticks.contains($0.id) }
        return Old(rest: dated ? "Recent or in use" : "Other images", note: "\(rows.count) · \(CleanFigure.sizeText(DockerModel.bytes(rows)))", button: docker.ticksLocked ? nil : all ? "Deselect All" : "Select All")
    }

    private static func row(_ row: DockerModel.Row, docker: DockerState) -> Row {
        let mark = docker.mark(of: row)
        let ticked = docker.ticks.contains(row.id)
        let control: Row.Control
        switch mark {
        case .removed: control = .mark(.done)
        case .removing: control = .mark(.running)
        case .kept: control = .mark(.warning)
        case .waiting, nil:
            switch row.lock {
            case .stays: control = .none
            case .running, .needs: control = .mark(.locked)
            // After a run or a failure nothing more can be ticked: an unticked box goes.
            case nil: control = docker.frozen && !ticked ? .none : .tick(on: ticked, locked: docker.ticksLocked || mark != nil)
            }
        }
        return Row(id: row.id, name: row.name, detail: row.detail, words: DockerModel.words(row, mark: mark), size: DockerModel.size(row),
                   bytes: row.bytes, sized: row.sized, ticked: ticked && row.lock == nil, control: control,
                   counted: ["i:", "c:", "v:"].contains { row.id.hasPrefix($0) }, old: row.old,
                   badge: row.kind == .volumes && row.lock == nil ? "Can’t undo" : nil)
    }

    private static func summary(_ docker: DockerState, report: FfiDockerReport, listed: [DockerModel.Row], picked: [DockerModel.Row]) -> Summary {
        let selected = DockerModel.bytes(picked)
        let legend = picked.isEmpty ? nothingSelected : "\(DockerModel.mark(picked).write(CleanFigure.sizeText(selected))) selected"
        guard docker.done == nil else {
            // The scan's total counts what is gone now: the card holds what is left (`held`), with no bar and no disk line.
            let floor = CleanSizeMark.floor(listed.contains { !$0.sized })
            return Summary(lead: "Docker holds", figure: floor.write(CleanFigure.sizeText(held(docker, report: report))), legend: legend,
                           share: 0, showsBar: false, disk: nil)
        }
        let total = DockerModel.total(report)
        return Summary(lead: "Docker holds", figure: CleanFigure.sizeText(total), legend: legend,
                       share: total == 0 ? 0 : min(Double(selected) / Double(total), 1), showsBar: true,
                       disk: report.diskBytes.map { "\(DockerModel.runtimeName(report.runtime))’s disk on this Mac \(CleanFigure.sizeText($0))" })
    }

    private static func result(_ docker: DockerState, rows: [DockerModel.Row], picked: [DockerModel.Row]) -> Result? {
        let removedSoFar = DockerModel.bytes(rows.filter { DockerModel.isGone($0, removed: docker.removed) })
        if docker.cleaning {
            return Result(mark: .running, title: "Removed so far \(CleanFigure.sizeText(removedSoFar))",
                          detail: "of \(DockerModel.mark(picked).write(CleanFigure.sizeText(DockerModel.bytes(picked)))) selected", stopping: docker.stopping)
        }
        // A new scan ends the last removal's line.
        guard !docker.isScanning, let done = docker.done else { return nil }
        // The engine may be gone before the size after is read: then the rows removed are all that is known.
        var words = [done.freed.map { "\(CleanFigure.sizeText($0)) freed inside Docker" }
                     ?? "Removed from Docker, at least \(CleanFigure.sizeText(removedSoFar))"]
        if done.kept > 0 { words.append("\(done.kept) not removed") }
        if let before = done.diskBefore, let after = done.diskAfter {
            words.append("disk on this Mac \(CleanFigure.sizeText(before)) → \(CleanFigure.sizeText(after)), it can shrink late")
        }
        return Result(mark: done.kept > 0 ? .warning : .symbol("checkmark"), title: words.joined(separator: " · "))
    }

    // MARK: Footer

    /// The selection's words and the sheet's one blue button: Clean, or Scan Again once a removal ended or spent the scan (D117).
    struct Footer: Equatable {
        let words: String
        let title: String
        let enabled: Bool
        /// The button scans again, with ⌘R, instead of asking to remove.
        let scansAgain: Bool
        let help: String?
    }

    static func footer(_ docker: DockerState, rows: [DockerModel.Row], picked: [DockerModel.Row]) -> Footer {
        if docker.cleaning {
            return Footer(words: docker.scanHeld ?? "", title: cleanTitle(picked), enabled: false, scansAgain: false, help: docker.scanHeld)
        }
        if docker.keepsList {
            let ended = docker.done != nil || docker.spent
            return Footer(words: CleanCopy.waitForScan, title: ended ? scanAgain : cleanTitle(picked), enabled: false, scansAgain: ended,
                          help: CleanCopy.waitForScan)
        }
        if docker.done != nil || docker.spent {
            let held = docker.scanHeld
            return Footer(words: held ?? docker.cleanHeld ?? "", title: scanAgain, enabled: held == nil, scansAgain: true, help: held)
        }
        let held = docker.cleanHeld
        let open = rows.filter { $0.lock == nil }.count
        let words = held ?? docker.scanHeld ?? (picked.isEmpty ? nothingSelected : "\(picked.count) of \(open) selected")
        return Footer(words: words, title: cleanTitle(picked), enabled: held == nil && !picked.isEmpty, scansAgain: false,
                      help: held ?? (picked.isEmpty ? "Nothing selected" : "Review what is removed before anything is"))
    }

    static func cleanTitle(_ picked: [DockerModel.Row]) -> String {
        picked.isEmpty ? "Clean…" : "Clean \(DockerModel.mark(picked).write(CleanFigure.sizeText(DockerModel.bytes(picked))))…"
    }

    // MARK: The runtime's app

    /// Docker Desktop's own icon stands for Docker (D12), also while the runtime is not known yet; another runtime keeps the symbol.
    nonisolated static func iconBundleID(_ runtime: FfiDockerRuntime?) -> String? {
        switch runtime {
        case nil, .dockerDesktop: "com.docker.docker"
        default: nil
        }
    }

    nonisolated static func openableBundleID(_ runtime: FfiDockerRuntime) -> String? {
        switch runtime {
        case .dockerDesktop: "com.docker.docker"
        case .orbStack: "dev.kdrag0n.MacVirt"
        case .rancherDesktop: "io.rancherdesktop.app"
        case .colima, .other: nil
        }
    }

    /// The runtime a phase names; nil before a scan read one.
    nonisolated static func runtime(of phase: DockerState.Phase) -> FfiDockerRuntime? {
        switch phase {
        case .ready(let report): report.runtime
        case .unavailable(.notRunning(let runtime, _, _)): runtime
        default: nil
        }
    }
}
