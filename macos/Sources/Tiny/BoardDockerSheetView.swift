import AppKit
import SwiftUI
import TinyEngine

// The board's Docker sheet (spec 2026-12-13-widget-board, track B; D90 to D94, D117 to D119, D200; renders "TinySift — Docker Sheet",
// "— Done" and "— Not running"), drawn over the dimmed board while `DockerPageSwitch` is on, on the shared
// tool-sheet blocks (`BoardToolSheet.swift`). `BoardDockerSheet` (logic) says what it shows. Objects are removed only through
// `DockerState.requestClean`, the page's one flow: a tool command behind the page's confirmation, with no Trash. Opening the sheet scans
// nothing (D94); a Docker scan cannot be stopped, so Stop is the removal's only.
//
// Public API
//   BoardDockerSheetView(docker:...)   the header, then the card, the four kinds and the footer, or the page's words where there is no list
//   BoardDockerSheetHost(state:)       the sheet on the window's live state
//   BoardAppIcon                       an installed app's icon by bundle id, read once per run

struct BoardDockerSheetView: View {
    struct Actions {
        var close: () -> Void = {}
        /// Back to the sheet `steps` back in the trail (D154).
        var trailBack: (Int) -> Void = { _ in }
        var clean: () -> Void = {}
        /// Opens the runtime's app and nothing else (D119); nil where the runtime has no app on this Mac.
        var open: (FfiDockerRuntime) -> (() -> Void)? = { _ in nil }
    }

    let docker: DockerState
    var now = Date()
    /// The sheets this one was opened from (D154): the crumb under the header names them.
    var trail: [BoardCrumbStep] = []
    var actions = Actions()
    /// The kinds whose `Show N more` was opened.
    @State private var expanded: Set<DockerModel.Kind> = []
    @FocusState private var focus: String?

    /// The width of the kind's symbol and of the empty column under it in the rows, so names start where the kind's name does.
    static let symbolColumn = BoardLayout.glyph

    var body: some View {
        let sheet = BoardDockerSheet.make(docker: docker, now: now)
        VStack(alignment: .leading, spacing: 0) {
            BoardToolHeader(title: BoardDockerSheet.title, caption: sheet.caption, offersScan: headerScans(sheet), scanHeld: docker.scanHeld,
                            scanAgain: scan, stop: {}, close: actions.close, trail: trail, trailBack: actions.trailBack) { EmptyView() }
            switch sheet.body {
            case .list(let list):
                // At the foot of the summary card (D361), or over a dimmed one.
                if docker.keepsList, let result = list.result { resultLine(result) }
                if let rescan = docker.rescan { BoardToolRescan(rescan: rescan) }
                if let problem = list.problem {
                    BoardToolNotice(text: problem) { EmptyView() }
                }
                BoardToolSummary(lead: list.summary.lead, figure: list.summary.figure, legend: list.summary.legend, share: list.summary.share,
                                 showsBar: list.summary.showsBar, note: list.summary.disk, spoken: list.summary.spoken,
                                 results: docker.keepsList ? nil : list.result.map { AnyView(resultLine($0)) })
                    .padding(.horizontal, BoardLayout.sheetInset)
                    .padding(.bottom, Theme.Space.s3)
                    .boardKept(docker.keepsList)
                groups(list.groups).boardKept(docker.keepsList)
                footer(list.footer)
            case .message(let message):
                BoardSheetCentred(givesWay: givesWay) { body(message) }
            }
        }
    }

    /// The header's Scan Again: beside a list that can still be cleaned. A sheet with no list holds its own button, and after a removal
    /// the footer's one button is Scan Again (D117).
    private func headerScans(_ sheet: BoardDockerSheet) -> Bool {
        guard case .list(let list) = sheet.body else { return false }
        return !list.footer.scansAgain
    }

    private func scan() { docker.scan() }

    /// A Docker that is not there, or not running, says so and how to go on; a job elsewhere does not change that.
    private var givesWay: Bool { if case .unavailable = docker.phase { false } else { true } }

    private func resultLine(_ result: BoardDockerSheet.Result) -> some View {
        let stop = result.stopping.map { stopping in
            [BoardToolResult.Action(title: stopping ? "Stopping…" : "Stop", enabled: !stopping, help: "Stop before the next item", run: docker.stop)]
        } ?? []
        return BoardToolResult(mark: result.mark, title: result.title, detail: result.detail, actions: stop)
    }

    // MARK: List

    private func groups(_ groups: [BoardDockerSheet.Group]) -> some View {
        let count = groups.reduce(0) { $0 + shown($1).count + 1 + ($1.old == nil ? 0 : 2) }
        return BoardToolList(ids: [], rows: count, focus: $focus, path: { _ in nil }, content: {
            ForEach(groups) { group in groupView(group) }
        })
    }

    private func shown(_ group: BoardDockerSheet.Group) -> [BoardDockerSheet.Row] {
        let hidden = Set(hidden(group).map(\.id))
        return group.rows.filter { !hidden.contains($0.id) }
    }

    private func hidden(_ group: BoardDockerSheet.Group) -> [BoardDockerSheet.Row] {
        guard !expanded.contains(group.kind) else { return [] }
        return Array(group.rows.filter(\.counted).dropFirst(BoardDockerSheet.rowLimit))
    }

    private func groupView(_ group: BoardDockerSheet.Group) -> some View {
        let folded = hidden(group)
        let rows = shown(group)
        let counted = rows.filter(\.counted)
        // The rows after the counted ones stand in their block, unless `Show N more` parts the two.
        let uncounted = rows.filter { !$0.counted && $0.id != DockerModel.untaggedID }
        let tail = folded.isEmpty ? uncounted : []
        let untagged = rows.filter { $0.id == DockerModel.untaggedID }
        return VStack(alignment: .leading, spacing: 0) {
            BoardToolGroupHeader(name: group.kind.title, figure: group.figure,
                                 tick: group.tick.map { mark in
                                     BoardToolTick(mark: mark, label: "All \(group.kind.title)", locked: docker.ticksLocked) { docker.toggle(kind: group.kind) }
                                 },
                                 kind: .init(symbol: group.kind.symbol, count: group.count, caption: group.kind.comesBack,
                                             captionSymbol: group.warns ? Severity.warning.symbol : nil, pictureWidth: Self.symbolColumn))
            if let old = group.old {
                BoardRows(untagged) { row in rowView(row) }
                heading(BoardDockerSheet.Old.title, note: old.note, button: old.button)
                let rest = counted.filter { !$0.old }
                BoardRows(counted.filter(\.old) + (rest.isEmpty ? tail : [])) { row in rowView(row) }
                if !rest.isEmpty {
                    heading(old.rest)
                    BoardRows(rest + tail) { row in rowView(row) }
                }
            } else {
                BoardRows(untagged + counted + tail) { row in rowView(row) }
            }
            if !folded.isEmpty {
                let picked = folded.filter(\.ticked).count
                BoardToolMoreLine(title: "Show \(folded.count) more · \(size(folded))", selected: picked > 0 ? "\(picked) selected" : nil,
                                  pictureWidth: Self.symbolColumn) { expanded.insert(group.kind) }
                    .accessibilityHint("Shows the rest of \(group.kind.title)")
            }
            if !folded.isEmpty { BoardRows(uncounted) { row in rowView(row) } }
        }
    }

    /// A heading inside Images, on the rows' inset, with the old ones' own `Select All`.
    private func heading(_ title: String, note: String? = nil, button: String? = nil) -> some View {
        HStack(spacing: Theme.Space.s2) {
            Text(title).font(.scaled(.body, .title)).foregroundStyle(Theme.Look.Board.value).lineLimit(1).accessibilityAddTraits(.isHeader)
            if let note { Text(note).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption).numerals().lineLimit(1) }
            Spacer(minLength: Theme.Space.s3)
            if let button {
                BoardRowButton(title: button, action: docker.toggleOldImages).accessibilityLabel("\(button), \(title)")
            }
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .frame(minHeight: BoardLayout.sheetItemMore)
    }

    private func size(_ rows: [BoardDockerSheet.Row]) -> String {
        CleanSizeMark.floor(rows.contains { !$0.sized }).write(CleanFigure.sizeText(rows.reduce(0) { $0 + $1.bytes }))
    }

    private func rowView(_ row: BoardDockerSheet.Row) -> some View {
        var tick: BoardToolTick?
        var mark: BoardToolRowMark?
        switch row.control {
        case .tick(let on, let locked):
            let label: String = row.detail.isEmpty ? row.name : row.name + BoardToolRow<EmptyView, EmptyView, EmptyView>.joiner(detail: row.detail) + row.detail
            tick = BoardToolTick(mark: on ? .on : .off, label: label, locked: locked,
                                 lockedReason: docker.cleanHeld ?? docker.scanHeld) { docker.toggle(row.id) }
        case .mark(let shown): mark = shown
        case .none: break
        }
        return BoardToolRow(id: row.id, name: row.name, detail: row.detail, badge: row.badge, reason: row.words,
                            // What cannot be undone, and why a removal failed.
                            reasonWraps: row.badge != nil || row.control == .mark(.warning), size: row.size, sizeQuiet: !row.ticked,
                            tick: tick, mark: mark, pictureWidth: Self.symbolColumn, focus: $focus, disclose: nil,
                            picture: { Color.clear }, hover: { EmptyView() }, details: { EmptyView() })
    }

    // MARK: Footer

    private func footer(_ footer: BoardDockerSheet.Footer) -> some View {
        BoardToolFooter(words: footer.words, actionTitle: footer.title, enabled: footer.enabled, help: footer.help,
                        shortcut: footer.scansAgain ? KeyboardShortcut("r", modifiers: .command) : nil,
                        scans: footer.scansAgain, nothingSelected: footer.words == BoardDockerSheet.nothingSelected, action: footer.scansAgain ? scan : actions.clean) { EmptyView() }
    }

    // MARK: No list

    private func body(_ message: BoardDockerSheet.Message) -> some View {
        VStack(spacing: Theme.Space.s4) {
            if let disk = message.disk { offBody(message, disk: disk) } else { plainBody(message) }
            if !message.others.isEmpty {
                VStack(spacing: 0) {
                    BoardRows(message.others) { other in
                        BoardToolRow(id: "disk:\(other.id)", name: other.name, detail: other.detail, reason: other.words, size: other.size,
                                     reservesTick: false, pictureWidth: 0, focus: $focus, disclose: nil,
                                     picture: { EmptyView() }, hover: { EmptyView() }, details: { EmptyView() })
                    }
                }
                .padding(.horizontal, BoardLayout.sheetInset)
            }
        }
    }

    /// The runtime is off, and its disk still says what it takes.
    private func offBody(_ message: BoardDockerSheet.Message, disk: BoardDockerSheet.Message.Disk) -> some View {
        VStack(spacing: Theme.Space.s3) {
            VStack(spacing: Theme.Space.s1) {
                Text(disk.figure).font(Theme.number(.figure)).foregroundStyle(Theme.Look.Board.value).lineLimit(1)
                Text(disk.caption).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.caption)
            }
            .accessibilityElement(children: .combine)
            Text("\(message.title). \(message.text)").font(.scaled(.label)).foregroundStyle(Theme.Look.Board.value).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Theme.Space.s2) { buttons(message) }.padding(.top, Theme.Space.s1)
            if let held = docker.scanHeld {
                Text(held).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.label).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: LookMessageCard<EmptyView>.textWidth)
        .padding(.vertical, Theme.Space.s6)
    }

    private func plainBody(_ message: BoardDockerSheet.Message) -> some View {
        let picture = message.runtime.flatMap { BoardDockerSheet.iconBundleID($0) }.flatMap(BoardAppIcon.image).map { image in
            AnyView(Image(nsImage: image).resizable().interpolation(.high).frame(width: BoardLayout.sheetMessagePicture, height: BoardLayout.sheetMessagePicture))
        }
        return BoardToolMessage(title: message.title, text: message.text, spinning: message.spinning,
                              held: message.button == nil ? nil : docker.scanHeld, picture: picture) { buttons(message) }
    }

    @ViewBuilder private func buttons(_ message: BoardDockerSheet.Message) -> some View {
        if let runtime = message.runtime, let open = actions.open(runtime) {
            BoardSheetButton(title: "Open \(DockerModel.runtimeName(runtime))", action: open)
        }
        switch message.button {
        case .scan:
            BoardActionButton(title: "Scan", action: scan).disabled(docker.scanHeld != nil).help(docker.scanHeld ?? "")
                .keyboardShortcut("r", modifiers: .command)
        case .scanAgain:
            // The body's one start is the action blue, as Large Files', Duplicates' and Projects' are.
            BoardActionButton(title: BoardDockerSheet.scanAgain, action: scan)
                .keyboardShortcut("r", modifiers: .command)
                .disabled(docker.scanHeld != nil).help(docker.scanHeld ?? "")
        case nil:
            EmptyView()
        }
    }
}

/// An installed app's own icon by its bundle id, read once per run; nil when the app is not on this Mac.
@MainActor enum BoardAppIcon {
    private static var icons: [String: NSImage] = [:]

    static func image(_ bundleID: String) -> NSImage? {
        if let kept = icons[bundleID] { return kept }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        icons[bundleID] = image
        return image
    }
}

/// The sheet on the window's state. Opening it scans nothing (D94); Scan, the ticks, Clean with its confirmation and Stop are the Docker
/// page's own calls.
struct BoardDockerSheetHost: View {
    let state: AppState

    var body: some View {
        let docker = state.docker
        TimelineView(.periodic(from: .now, by: 60)) { context in
            BoardSheetFrame(close: close) {
                BoardDockerSheetView(docker: docker, now: context.date, trail: state.boardCrumb(now: context.date), actions: actions)
                    .boardHold(state.boardHold(for: .docker))
                    // Each scan draws its own list: an opened `Show N more` never carries to the next one.
                    .id(docker.scannedAt)
            }
        }
    }

    private func close() { state.boardSheet = nil }

    private var actions: BoardDockerSheetView.Actions {
        let docker = state.docker
        return BoardDockerSheetView.Actions(
            close: close,
            trailBack: { state.boardBack(steps: $0) },
            clean: {
                docker.requestClean { copy, decide in
                    ConfirmDialog.confirmMove(copy, unavailable: { docker.confirmationUnavailable(); decide(false) }, finish: decide)
                }
            },
            open: { runtime in
                guard let id = BoardDockerSheet.openableBundleID(runtime),
                      let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
                return { NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) }
            })
    }
}
