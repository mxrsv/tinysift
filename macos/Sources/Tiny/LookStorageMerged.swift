import SwiftUI
import TinyEngine

// Storage keeps the parent levels mounted so Back restores their scroll position.

struct LookStorageMergedPage: View {
    let state: AppState

    var body: some View {
        let levels = state.storageLevels
        ZStack {
            layer(shown: levels.atTop) { LookStorageTopLevel(state: state) }
            ForEach(Array(levels.stack.enumerated()), id: \.offset) { index, level in
                layer(shown: index == levels.stack.count - 1) { levelView(level) }
            }
        }
        .background { StorageBackGestures(enabled: !levels.atTop) { state.storageBack() } }
    }

    /// A level under the one shown stays alive (its scroll and focus kept) but draws nothing, takes no click and no shortcut.
    private func layer<Content: View>(shown: Bool, @ViewBuilder _ content: () -> Content) -> some View {
        content()
            .opacity(shown ? 1 : 0)
            .allowsHitTesting(shown)
            .disabled(!shown)
            .accessibilityHidden(!shown)
    }

    @ViewBuilder private func levelView(_ level: StorageLevel) -> some View {
        switch level {
        case .applications: LookApplicationsLevel(state: state)
        case .group(let group): LookStorageGroupLevel(state: state, group: group)
        case .notMeasured: LookStorageGapLevel(state: state)
        case .folder: LookStorageFolderLevel(state: state)
        }
    }
}

/// Storage's top: the toolbar (`‹` disabled, `Storage` and the disk's state, `Find Large Files`, `⋯`, the Measure slot), the summary
/// card, and the list card of the groups.
struct LookStorageTopLevel: View {
    let state: AppState
    @Environment(\.permissions) private var permissions

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            StorageLevelToolbar(state: state, status: LookStorageStatus.of(capacity), menu: menu) {
                if state.listedScreens.contains(.largeFiles) {
                    LookButton(title: LargeFilesEntry.toolbarTitle, height: LookToolbarLayout.control) { state.openLargeFiles() }
                        .help("Open Large Files")
                }
            } trailing: {
                LookMeasureSlot(breakdown: state.breakdown)
            }
            VStack(spacing: LookFrame.gap) {
                LookStorageSummaryCard(capacity: capacity, diskName: diskName,
                                       bar: LookDiskBar.bar(report, measuring: measuring, capacity: capacity))
                list
            }
            .padding(.top, LookFrame.gap)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .padding(.horizontal, LookFrame.side).padding(.bottom, LookFrame.bottom)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .lookSurface(.panel)
        .lookFloatingNotice { toast }
    }

    private var breakdown: DiskBreakdownState { state.breakdown }
    private var report: FfiDiskBreakdown? { breakdown.result?.report }
    private var measuring: Bool { breakdown.isMeasuring }
    private var capacity: LookCapacity {
        let sample = LookDiskBar.capacity(measuring ? nil : report, fallback: state.storage.capacity)
        return LookCapacity(capacity: sample, report: nil, cells: [], sameVolume: false)
    }
    private var diskName: String { state.storage.diskCapacity.map(StorageState.diskTitle) ?? "Startup disk" }
    private var used: UInt64? { (measuring ? nil : report?.usedBytes) ?? state.storage.diskCapacity.flatMap(StorageState.usedBytes) }

    @ViewBuilder private var list: some View {
        switch breakdown.phase {
        case .failed(let message) where report == nil:
            failed(message)
        default:
            LookStorageGroupList(state: state, diskName: diskName, used: used)
        }
    }

    /// A failure with no result (WF13): the same words as today; the Measure slot reads `Try Again`.
    @ViewBuilder private func failed(_ message: String) -> some View {
        if message == DiskBreakdownState.busyMessage {
            LookMessageCard(symbol: "info.circle", tint: Theme.Look.ink2, title: "Another operation is running",
                            text: "Nothing was measured. Measure again when it finishes.", actions: []) { EmptyView() }
        } else {
            LookMessageCard(symbol: "xmark.octagon.fill", tint: Theme.Look.critical, title: "The measurement couldn’t finish",
                            text: "“\(DiskBreakdownState.failureDetail(message))” Nothing from the unfinished walk is shown.", actions: []) { EmptyView() }
        }
    }

    /// `⋯` at the top (action audit): the folder scans that used to start the page. Before the first scan after a skipped permission step,
    /// `Scan Home Folder` opens the folder level unscanned, whose toolbar asks first (R7).
    private var menu: [LookMenuItem] {
        let storage = state.storage
        let asks = permissions?.asksBeforeScan == true
        return [LookMenuItem(title: "Scan Home Folder", enabled: !storage.scanBlocked) {
                    if asks { state.storageLevels.reset(to: .folder) } else { _ = storage.scan(NSHomeDirectory()) }
                },
                LookMenuItem(title: "Choose Folder…", enabled: !storage.scanBlocked) { StorageFolderPicker.choose(then: storage) }]
    }

    /// A failed Measure Again over an earlier result: the result stays, the failure floats over the page's foot (WF13).
    @ViewBuilder private var toast: some View {
        let breakdown = breakdown
        if let toast = breakdown.toast {
            let title = toast == DiskBreakdownState.saveFailedMessage ? "Measurement couldn’t be saved" : "The measurement couldn’t finish"
            LookFloatingNotice(mark: .critical, title: title, detail: DiskBreakdownState.failureDetail(toast), dismiss: { breakdown.dismissToast() })
        }
    }
}

/// The toolbar's one Measure slot ("Buttons stay put"): `Measure Disk` before any result, quiet because the intro card holds the page's one
/// filled `Measure Disk` (A17), `Stop` while measuring (also Esc), `Measure Again` after, `Try Again` after a failure with no result. It
/// keeps one width, so nothing beside it moves.
struct LookMeasureSlot: View {
    let breakdown: DiskBreakdownState

    var body: some View {
        ZStack {
            // The widest face, unseen, holds the slot's width.
            LookButton(title: "Measure Again", leading: "arrow.clockwise", height: LookToolbarLayout.control) {}.hidden()
            face
        }
        .fixedSize()
    }

    @ViewBuilder private var face: some View {
        let breakdown = breakdown
        if breakdown.isMeasuring {
            LookButton(title: "Stop", leading: "stop.fill", height: LookToolbarLayout.control, fills: true) { breakdown.cancel() }
                .keyboardShortcut(.cancelAction)
                .help("Stop measuring. Nothing partial is kept")
        } else if breakdown.result != nil {
            LookButton(title: "Measure Again", leading: "arrow.clockwise", height: LookToolbarLayout.control, fills: true) { breakdown.measure() }
                .disabled(breakdown.blocked).help(breakdown.heldReason ?? "Measure the disk again")
        } else if case .failed = breakdown.phase {
            LookButton(title: "Try Again", leading: "arrow.clockwise", height: LookToolbarLayout.control, fills: true) { breakdown.measure() }
                .disabled(breakdown.blocked).help(breakdown.heldReason ?? "Measure the disk again")
        } else {
            LookButton(title: "Measure Disk", leading: "internaldrive", height: LookToolbarLayout.control) {
                breakdown.measure()
            }
            .disabled(breakdown.blocked).help(breakdown.heldReason ?? "See what holds the space in use")
        }
    }
}

/// The breakdown's list card (WF10, A8, A9): the disk with how old the result is (or the walk's count while measuring), the strip of
/// `Used`, `Measured` and `Not measured`, then one row per group and `Not measured` last; while measuring the groups wait in WF3's order
/// and only `Applications` opens. Before any result, and with none saved (A16), the card holds the intro and the page's one filled
/// `Measure Disk` in place of the rows, so `Applications` is not offered here until a measurement starts (A17).
struct LookStorageGroupList: View {
    let state: AppState
    let diskName: String
    let used: UInt64?
    @FocusState private var focusedRow: String?

    var body: some View {
        let breakdown = state.breakdown
        let measuring = breakdown.isMeasuring
        let report = breakdown.result?.report
        VStack(spacing: 0) {
            header(measuring: measuring)
            if report == nil && !measuring {
                intro
            } else {
                groups(report: report, measuring: measuring)
            }
        }
        .padding(.horizontal, Theme.Space.s2).padding(.bottom, Theme.Space.s2)
        .lookCard()
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .contain).accessibilityLabel("Why \(diskName) is full")
    }

    /// First open with nothing measured or saved (A17, mock `Lần đầu`): what is measured, how long, that nothing moves, and the page's one
    /// filled `Measure Disk`; the toolbar's slot stays, quiet.
    private var intro: some View {
        let breakdown = state.breakdown
        return VStack(spacing: Theme.Space.s3) {
            LookCategoryTile(symbol: "internaldrive", size: Theme.LookSize.detailIcon, glyph: .large, radius: Theme.Radius.card, tone: Theme.Look.diskTile)
            Text("See what holds your disk").font(.scaled(.heading, .title)).multilineTextAlignment(.center)
            Text(LookStorageIntro.text(diskName: diskName)).font(.scaled(.base)).foregroundStyle(Theme.Look.ink2)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            LookButton(title: "Measure Disk", kind: .filled, leading: "internaldrive") { breakdown.measure() }
                .disabled(breakdown.blocked).help(breakdown.heldReason ?? "See what holds the space in use")
                .padding(.top, Theme.Space.s1)
        }
        .frame(maxWidth: LookMessageCard<EmptyView>.textWidth)
        .padding(Theme.Space.s5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private func groups(report: FfiDiskBreakdown?, measuring: Bool) -> some View {
        let breakdown = state.breakdown
        let rows = LookDiskRows.rows(report, measuring: measuring, measuredWithAccess: breakdown.result?.measuredWithAccess ?? false)
        LookDiskStrip(strip: LookDiskRows.strip(report, measuring: measuring, used: used,
                                                measuredWithAccess: breakdown.result?.measuredWithAccess ?? false))
        HStack(spacing: Theme.Space.s3) {
            Text("Group").frame(maxWidth: .infinity, alignment: .leading)
            Text("Share of used").frame(width: Theme.LookSize.tableBarWidth, alignment: .leading).opacity(measuring ? 0 : 1)
            Text("Size").frame(width: Theme.LookSize.storageSize, alignment: .trailing)
            Color.clear.frame(width: Theme.Space.s3)
        }
        .font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
        .padding(.leading, Theme.Space.s2 + LookLegend.dot + Theme.Space.s3 + Theme.LookSize.rowMark + Theme.Space.s2).padding(.trailing, Theme.Space.s2)
        .frame(height: Theme.LookSize.smallControl, alignment: .bottom)
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    let level = Self.level(of: row)
                    let opens = report != nil && !measuring || level == .applications
                    LookStorageGroupRow(row: row, striped: index.isMultiple(of: 2), measuring: measuring,
                                        opens: opens, levels: state.storageLevels, focus: $focusedRow) {
                        state.openStorageLevel(level)
                    }
                }
            }
            .padding(.vertical, Theme.Space.s1)
            .onMoveCommand { direction in move(direction, rows: rows, report: report, measuring: measuring) }
        }
        .scrollIndicators(.automatic)
    }

    /// Up and Down move the focus; Right opens the focused row, as Enter does (A11).
    private func move(_ direction: MoveCommandDirection, rows: [LookDiskRow], report: FfiDiskBreakdown?, measuring: Bool) {
        switch direction {
        case .up, .down:
            if let next = LookKeyboard.row(from: focusedRow, in: rows.map(\.id), down: direction == .down) { focusedRow = next }
        case .right:
            guard let row = rows.first(where: { $0.id == focusedRow }) else { return }
            let level = Self.level(of: row)
            if report != nil && !measuring || level == .applications { state.openStorageLevel(level) }
        default:
            break
        }
    }

    private func header(measuring: Bool) -> some View {
        let breakdown = state.breakdown
        return HStack(spacing: Theme.Space.s2) {
            LookCategoryMark(disk: "/")
            Text(diskName).font(.scaled(.label, .value)).lineLimit(1)
            Spacer(minLength: Theme.Space.s2)
            if measuring {
                LookBar(share: breakdown.fraction ?? 0, color: Theme.Look.data).frame(width: Theme.LookSize.tableBarWidth)
                if let progress = breakdown.progress {
                    Text(LookDiskRows.walked(progress)).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).numerals().lineLimit(1)
                }
            } else if let result = breakdown.result {
                // A saved result can be days old (A16): the age follows the clock while the page shows.
                TimelineView(.everyMinute) { context in
                    Text("Measured \(LookDiskRows.age(of: result.at, at: context.date))").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
                        .lineLimit(1)
                }
            }
        }
        .frame(height: Theme.LookSize.smallControl + Theme.Space.s2)
        .padding(.horizontal, Theme.Space.s2)
    }

    static func level(of row: LookDiskRow) -> StorageLevel {
        switch row.kind {
        case .group(let group): group == .applications ? .applications : .group(group)
        case .gap: .notMeasured
        }
    }
}

/// One group, or `Not measured` (WF10, A8 to A11): its hue, its tile, the name, the share of the used space, the size (`Calculating…` while
/// the walk runs, empty before one), and `›` when it opens. The whole row opens its level; hover lights it and the pointer is a hand.
struct LookStorageGroupRow: View {
    let row: LookDiskRow
    let striped: Bool
    let measuring: Bool
    let opens: Bool
    let levels: StorageLevels
    let focus: FocusState<String?>.Binding
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        let hue = row.kind == .gap ? Theme.Look.hatch : (LookFolderHues.color(rank: row.rank) ?? Theme.Look.idle)
        let face = HStack(spacing: Theme.Space.s3) {
            LookSwatch(color: row.pending ? Theme.Look.track : hue, form: .dot, hatched: row.kind == .gap && !row.pending)
            HStack(spacing: Theme.Space.s2) {
                LookStorageGroupIcon(kind: row.kind, warning: row.warning, complete: row.kind == .gap && row.bytes == 0)
                Text(row.name).font(.scaled(.base)).lineLimit(1).foregroundStyle(Theme.Look.ink)
                if row.warning { Text("Needs Full Disk Access").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            LookBar(share: row.share, color: row.kind == .gap ? Theme.Look.hatch : hue).frame(width: Theme.LookSize.tableBarWidth)
                .opacity(row.pending ? 0 : 1)
            size.frame(minWidth: Theme.LookSize.storageSize, alignment: .trailing)
            Image(systemName: "chevron.right").font(.icon(.micro, weight: .semibold)).foregroundStyle(Theme.Look.ink3)
                .frame(width: Theme.Space.s3).opacity(opens ? 1 : 0).accessibilityHidden(true)
        }
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: Theme.LookSize.folderRow)
        .background {
            let shape = RoundedRectangle(cornerRadius: Theme.Radius.listRow)
            if hovering && opens { shape.fill(Theme.Look.hover) } else if striped { shape.fill(Theme.Look.stripe) }
        }
        .storageLit(levels, id: row.id)
        Group {
            if opens {
                face.onHover { hovering = $0 }
                    .statsActivatable(cornerRadius: Theme.Radius.listRow, focus: focus, id: row.id, onReturn: open, action: open)
                    .handCursor()
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint("Opens \(row.name)")
            } else {
                face.help("Opens when the measurement ends")
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([row.name, row.bytes.map(ResourceFormat.fileBytes) ?? (measuring ? "calculating" : nil),
                             row.warning ? "needs Full Disk Access" : nil].compactMap { $0 }.joined(separator: ", "))
    }

    @ViewBuilder private var size: some View {
        if let bytes = row.bytes {
            Text(ResourceFormat.fileBytes(bytes)).font(.scaled(.base, .value)).numerals().lineLimit(1).fixedSize()
        } else if measuring {
            // macOS's own wording while it adds up (A8 Inferred, `ref-macos-storage-merge.png`).
            HStack(spacing: Theme.Space.s1) {
                ProgressView().progressViewStyle(.circular).controlSize(.mini)
                Text("Calculating…").font(.scaled(.base)).foregroundStyle(Theme.Look.ink3).lineLimit(1).fixedSize()
            }
        } else {
            Color.clear.frame(height: 1)
        }
    }
}

/// The intro's words (A17, mock `Lần đầu`).
enum LookStorageIntro {
    static func text(diskName: String) -> String {
        "TinySift measures each group on \(diskName): apps, documents, developer files, System Data. It takes a few minutes and moves "
            + "nothing. The result is kept until you measure again."
    }
}
