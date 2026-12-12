import SwiftUI
import TinyEngine

// The Docker page (spec tiny-cli 2026-12-04-docker-page; mock `mock/index.html`): every image, container, volume and the build cache of
// the engine on this Mac, ticked row by row. Before a scan, while one runs and when there is no engine to read the page is a hub. The
// page draws `DockerModel`'s rows and `DockerState`'s ticks; the only removal is `DockerState.requestClean`.
//
// Public API
//   LookDockerPage(state:)   the page, behind `DockerPageSwitch`

struct LookDockerPage: View {
    let state: AppState

    private var docker: DockerState { state.docker }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LookPageToolbar(title: AppState.Screen.docker.title, status: {
                Text(status)
            }, controls: {
                if docker.phase != .idle {
                    LookIconButton(symbol: "arrow.clockwise", label: "Scan Again", boxed: true, height: LookToolbarLayout.control) { docker.scan() }
                        .disabled(docker.scanHeld != nil).help(docker.scanHeld ?? "Scan Again")
                        .background {
                            LookShortcutButton(title: "Scan Again", key: KeyboardShortcut("r", modifiers: .command),
                                               enabled: docker.scanHeld == nil) { docker.scan() }
                        }
                }
            })
            .padding(.horizontal, LookFrame.side)
            if let report = docker.report, !DockerModel.isEmpty(report) || docker.done != nil {
                results(report)
            } else {
                hub.padding(.horizontal, LookFrame.side)
            }
        }
        .padding(.bottom, LookFrame.bottom)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .lookSurface(.panel)
    }

    private var status: String {
        switch docker.phase {
        case .idle: "Not scanned yet"
        case .scanning: "Scanning…"
        case .failed: "Scan failed"
        case .ready(let report):
            docker.cleaning ? "Removing…" : docker.done != nil ? "Done" : "\(DockerModel.runtimeName(report.runtime)) · running"
        case .unavailable(let scan): Self.title(scan)
        }
    }

    private static func title(_ scan: FfiDockerScan) -> String {
        switch scan {
        case .ready: ""
        case .notInstalled: "Docker isn't on this Mac"
        case .notRunning(let runtime, _): "\(DockerModel.runtimeName(runtime)) isn't running"
        case .remote(let host): "Docker points at \(host), not this Mac"
        case .error: "Docker could not be read"
        }
    }

    // MARK: Hub

    private var hub: some View {
        let scanning = docker.isScanning
        let (heading, sentence) = words
        return VStack(spacing: Theme.Space.s3) {
            LookRingHub(phase: scanning ? .counting : .idle, spoken: "Docker", symbol: AppState.Screen.docker.icon)
                .padding(.bottom, Theme.Space.s1)
            Text(heading).font(.scaled(LookScanHeroLayout.titleStep, .title)).lineLimit(2).accessibilityAddTraits(.isHeader)
            Text(sentence).font(.scaled(.base)).foregroundStyle(Theme.Look.ink2)
                .lineLimit(LookLargeFilesHub.sentenceLines).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: LookMessageCard<EmptyView>.textWidth)
            if !scanning {
                LookButton(title: docker.phase == .idle ? "Start Scan" : "Scan Again", kind: .filled, leading: "magnifyingglass") { docker.scan() }
                    .disabled(docker.scanHeld != nil).help(docker.scanHeld ?? "")
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(height: LookScanHeroLayout.blockHeight, alignment: .top)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var words: (String, String) {
        let reads = "TinySift reads Docker through its engine. Start it, then scan again."
        switch docker.phase {
        case .idle: return ("See what Docker holds", "Lists images, containers, volumes and build cache. Nothing is removed until you ask.")
        case .scanning: return ("Scanning Docker…", "A sleeping engine takes a few seconds to wake.")
        case .failed(let message): return ("Docker could not be read", message)
        case .ready: return ("Docker holds nothing on this Mac", "No image, container, volume or build cache.")
        case .unavailable(let scan):
            switch scan {
            case .notInstalled(let disk):
                return (Self.title(scan), disk.map { "A Docker disk of \(CleanFigure.sizeText($0)) is still on this Mac." }
                        ?? "No docker command was found.")
            case .notRunning: return (Self.title(scan), reads)
            case .remote: return (Self.title(scan), "Nothing was read or changed.")
            case .error(let reason): return (Self.title(scan), reason)
            case .ready: return ("", "")
            }
        }
    }

    // MARK: Results

    private func results(_ report: FfiDockerReport) -> some View {
        let rows = docker.rows
        let picked = DockerModel.picked(rows, ticks: docker.ticks)
        return VStack(alignment: .leading, spacing: Theme.Space.s3) {
            hero(report, picked: picked)
            if let problem = docker.problem {
                Text(verbatim: problem).font(.scaled(.caption)).foregroundStyle(Theme.Look.warning).lineLimit(2).help(problem)
            }
            LookDockerList(docker: docker, rows: rows)
        }
        .padding(.top, Theme.Space.s1)
        .padding(.bottom, LookFloatingNotice.clearance)
        .padding(.horizontal, LookFrame.side)
        .lookTableScroll(rows: rows.count)
    }

    private func hero(_ report: FfiDockerReport, picked: [DockerModel.Row]) -> some View {
        let bytes = DockerModel.bytes(picked)
        let total = DockerModel.total(report)
        let removedSoFar = DockerModel.bytes(picked.filter { DockerModel.isGone($0, removed: docker.removed) })
        // The engine may be gone before the size after is read: then the rows removed are all that is known.
        let shown = docker.done.map { $0.freed ?? removedSoFar } ?? (docker.cleaning ? removedSoFar : bytes)
        let figure = CleanFigure(bytes: shown)
        let lead = docker.done == nil && !docker.cleaning ? DockerModel.mark(picked).lead : ""
        let label = if let done = docker.done { done.freed == nil ? "Removed from Docker, at least" : "Freed inside Docker" }
            else { docker.cleaning ? "Removed so far" : lead.isEmpty ? "Ready to clean" : "Ready to clean, \(lead)" }
        return VStack(alignment: .leading, spacing: Theme.Space.s3) {
            HStack(alignment: .center, spacing: Theme.Space.s4) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(label).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                        Text(figure.value).font(.scaled(.hero, .title)).numerals().lineLimit(1)
                        Text(figure.unit).font(.scaled(.heading, .title)).foregroundStyle(Theme.Look.ink2).lineLimit(1)
                        Text(note(total)).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(2)
                            .padding(.leading, Theme.Space.s1)
                    }
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: Theme.Space.s3)
                button(size: DockerModel.mark(picked).write(CleanFigure.sizeText(bytes)), empty: picked.isEmpty)
            }
            if docker.done == nil {
                let whole = Double(max(1, total))
                LookStackedBar(segments: [
                    .init(name: "Clean takes", value: CleanFigure.sizeText(bytes), share: Double(bytes) / whole, color: Theme.Look.action),
                    .init(name: "Stays", value: CleanFigure.sizeText(total > bytes ? total - bytes : 0),
                          share: Double(total > bytes ? total - bytes : 0) / whole, color: Theme.Look.track)
                ], gap: 2, minimum: 4)
                .frame(height: Theme.LookSize.rowBar * 2)
                HStack(spacing: Theme.Space.s3) {
                    legend("Clean takes", bytes, Theme.Look.action)
                    legend("Stays", total > bytes ? total - bytes : 0, Theme.Look.track)
                    Spacer(minLength: Theme.Space.s3)
                    if let disk = report.diskBytes {
                        Text("\(DockerModel.runtimeName(report.runtime))'s disk on this Mac \(CleanFigure.sizeText(disk))")
                            .font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
                    }
                }
            }
        }
    }

    private func legend(_ name: String, _ bytes: UInt64, _ color: Color) -> some View {
        HStack(spacing: Theme.Space.s1) {
            Circle().fill(color).frame(width: Theme.LookSize.runDot, height: Theme.LookSize.runDot)
            Text(name).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
            Text(CleanFigure.sizeText(bytes)).font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.ink).numerals()
        }
        .accessibilityElement(children: .combine)
    }

    private func note(_ total: UInt64) -> String {
        if docker.cleaning { return "of \(CleanFigure.sizeText(DockerModel.bytes(docker.picked))) ticked" }
        guard let done = docker.done else { return "Docker holds \(CleanFigure.sizeText(total))" }
        var words: [String] = []
        if done.kept > 0 { words.append("\(done.kept) not removed") }
        if let before = done.diskBefore, let after = done.diskAfter {
            words.append("disk on this Mac \(CleanFigure.sizeText(before)) → \(CleanFigure.sizeText(after)), it can shrink late")
        }
        return words.joined(separator: " · ")
    }

    @ViewBuilder private func button(size: String, empty: Bool) -> some View {
        if docker.cleaning {
            LookButton(title: docker.stopping ? "Stopping…" : "Stop", leading: "stop.fill") { docker.stop() }
                .disabled(docker.stopping)
        } else {
            let held = docker.cleanHeld ?? (empty ? "Nothing is ticked" : nil)
            LookHeroForwardButton(title: empty ? "Clean…" : "Clean \(size)…", symbol: "xmark.bin",
                                  enabled: held == nil, help: held, tile: Theme.Look.pageTile(.docker), folded: false) {
                docker.requestClean { copy, decide in
                    ConfirmDialog.confirmMove(copy, unavailable: { docker.confirmationUnavailable(); decide(false) }, finish: decide)
                }
            }
        }
    }
}

/// The four kinds, each a header with what removing one means, then its rows.
private struct LookDockerList: View {
    let docker: DockerState
    let rows: [DockerModel.Row]

    var body: some View {
        let largest = max(1, rows.map(\.bytes).max() ?? 1)
        LazyVStack(spacing: Theme.Space.s1) {
            ForEach(DockerModel.Kind.allCases, id: \.self) { kind in
                let group = rows.filter { $0.kind == kind && !(docker.done != nil && DockerModel.isGone($0, removed: docker.removed)) }
                if !group.isEmpty {
                    header(kind, group)
                    ForEach(group) { row in
                        LookDockerRow(row: row, ticked: docker.ticks.contains(row.id), share: Double(row.bytes) / Double(largest),
                                      mark: mark(row), frozen: docker.frozen) { docker.toggle(row.id) }
                    }
                }
            }
        }
    }

    /// A row of many objects shows the worst of them, then what is still going.
    private func mark(_ row: DockerModel.Row) -> DockerState.Mark? {
        let marks = row.objects.compactMap { docker.marks[$0] }
        if let kept = marks.first(where: { if case .kept = $0 { true } else { false } }) { return kept }
        if marks.contains(.removing) { return .removing }
        if marks.contains(.waiting) { return .waiting }
        return marks.first
    }

    private func header(_ kind: DockerModel.Kind, _ group: [DockerModel.Row]) -> some View {
        let open = group.filter { $0.lock == nil }
        let ticked = open.filter { docker.ticks.contains($0.id) }.count
        return HStack(spacing: Theme.Space.s3) {
            if kind == .volumes || open.isEmpty || docker.frozen {
                Color.clear.frame(width: Theme.LookSize.tickBox, height: Theme.LookSize.tickBox)
            } else {
                LookTickBox(mark: ticked == 0 ? .off : ticked == open.count ? .on : .mixed)
                    .tickPress { docker.toggle(kind: kind) }
                    .accessibilityLabel("All \(kind.title)")
            }
            Image(systemName: kind.symbol).font(.icon(.small)).foregroundStyle(Theme.Look.ink3)
                .frame(width: Theme.LookSize.tickBox).accessibilityHidden(true)
            Text(kind.title).font(.scaled(.base, .title)).foregroundStyle(Theme.Look.ink)
            if kind != .cache, let report = docker.report {
                Text("· \(DockerModel.count(kind, in: report, removed: docker.done == nil ? [] : docker.removed))")
                    .font(.scaled(.base)).foregroundStyle(Theme.Look.ink3)
            }
            HStack(spacing: Theme.Space.s1) {
                if kind == .volumes { Image(systemName: "exclamationmark.triangle").font(.icon(.small)).accessibilityHidden(true) }
                Text(kind.comesBack).font(.scaled(.caption)).lineLimit(1)
            }
            .foregroundStyle(kind == .volumes ? Theme.Look.warning : Theme.Look.ink3)
            .frame(maxWidth: .infinity, alignment: .trailing)
            Text(CleanFigure.sizeText(DockerModel.bytes(group))).font(.scaled(.base, .value)).numerals().lineLimit(1)
                .frame(width: 80, alignment: .trailing)
        }
        .padding(.top, Theme.Space.s2)
        .accessibilityAddTraits(.isHeader)
    }
}

private struct LookDockerRow: View {
    let row: DockerModel.Row
    let ticked: Bool
    let share: Double
    let mark: DockerState.Mark?
    let frozen: Bool
    let toggle: () -> Void

    private var open: Bool { row.lock == nil && mark == nil && !frozen }

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            tick
            // The header's icon column, so names start where titles do.
            Color.clear.frame(width: Theme.LookSize.tickBox, height: 0)
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                Text(row.name).font(.scaled(.base)).foregroundStyle(row.lock == nil ? Theme.Look.ink : Theme.Look.ink3)
                    .lineLimit(1).truncationMode(.middle)
                Text(row.detail).font(.scaled(.second)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .help("\(row.name)\(row.detail)")
            HStack(spacing: Theme.Space.s1) {
                if row.live && mark == nil {
                    Circle().fill(Theme.Look.ok).frame(width: Theme.LookSize.runDot, height: Theme.LookSize.runDot)
                }
                Text(words).font(.scaled(.second)).foregroundStyle(row.lock == nil ? Theme.Look.ink2 : Theme.Look.ink3)
                    .lineLimit(1).truncationMode(.tail)
            }
            .help(words)
            .frame(width: 220, alignment: .leading)
            // A row with nothing to measure draws no bar.
            Group {
                if row.bytes > 0 {
                    LookBar(share: share, color: row.lock == nil ? Theme.Look.neutralMark : Theme.Look.restBar)
                } else {
                    Color.clear
                }
            }
            .frame(width: Theme.LookSize.tableBarWidth)
            Text(DockerModel.size(row)).font(.scaled(.base, .value)).foregroundStyle(row.lock == nil ? Theme.Look.ink : Theme.Look.ink3)
                .numerals().lineLimit(1).frame(width: 80, alignment: .trailing)
        }
        .padding(.vertical, Theme.Space.s1)
        .frame(minHeight: Theme.LookSize.stackedRow)
        // Only the box ticks (owner, 2026-12-11).
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.name)\(row.detail), \(DockerModel.size(row)), \(words)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if open { toggle() } }
        .accessibilityValue(open ? (ticked ? "Included" : "Left out") : "Cannot be picked")
    }

    private var words: String {
        switch mark {
        case .waiting: return "Waiting"
        case .removing: return "Removing…"
        case .removed: return "Removed"
        case .kept(let reason): return "Not removed: \(reason)"
        case nil:
            if case .needs(let name) = row.lock { return "Tick \(name) first" }
            return row.status
        }
    }

    @ViewBuilder private var tick: some View {
        switch mark {
        case .removed:
            Image(systemName: "checkmark.circle.fill").font(.icon(.medium)).foregroundStyle(Theme.Look.ok)
                .frame(width: Theme.LookSize.tickBox, height: Theme.LookSize.tickBox)
        case .removing:
            ProgressView().controlSize(.small).frame(width: Theme.LookSize.tickBox, height: Theme.LookSize.tickBox)
        case .kept:
            Image(systemName: "exclamationmark.triangle").font(.icon(.small)).foregroundStyle(Theme.Look.warning)
                .frame(width: Theme.LookSize.tickBox, height: Theme.LookSize.tickBox)
        case .waiting, nil:
            switch row.lock {
            // Nothing here to take: no box that could never be ticked.
            case .stays: Color.clear.frame(width: Theme.LookSize.tickBox, height: Theme.LookSize.tickBox)
            // Held by something running or by a container: a filled, borderless box reads as unavailable.
            case .running, .needs:
                Image(systemName: "lock").font(.icon(.small)).foregroundStyle(Theme.Look.ink3)
                    .frame(width: Theme.LookSize.tickBox, height: Theme.LookSize.tickBox)
            case nil:
                // After a run or a failure nothing more can be ticked: an unticked box goes.
                if frozen && !ticked {
                    Color.clear.frame(width: Theme.LookSize.tickBox, height: Theme.LookSize.tickBox)
                } else {
                    LookTickBox(mark: ticked ? .on : .off).tickPress(enabled: open, action: toggle)
                }
            }
        }
    }
}
