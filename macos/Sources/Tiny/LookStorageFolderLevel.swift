import AppKit
import SwiftUI
import TinyEngine

// A folder's contents and the actions scoped to it.

struct LookStorageFolderLevel: View {
    let state: AppState
    @State private var order = LookStorageOrder()
    @State private var query = ""
    @State private var searching = false
    /// The grouped `N smaller items` row was opened: every entry of this folder is listed.
    @State private var showsSmaller = false
    @Environment(\.permissions) private var permissions
    @Environment(\.lookStorageSearchOpen) private var searchOpen

    var body: some View {
        let storage = state.storage
        let shown = storage.report ?? storage.opening?.report
        VStack(alignment: .leading, spacing: 0) {
            StorageLevelToolbar(state: state, menu: menu(shown)) { controls(shown) }
            Group {
                if let shown {
                    VStack(spacing: LookFrame.gap) {
                        folderHero(shown)
                        list(shown)
                    }
                } else { hero }
            }
            .padding(.top, LookFrame.gap)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .padding(.horizontal, LookFrame.side).padding(.bottom, LookFrame.bottom)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .lookSurface(.panel)
        .onChange(of: searchOpen, initial: true) { if searchOpen { searching = true } }
        // Another folder on screen: the search and the opened group were for the last one.
        .onChange(of: storage.path) {
            query = ""
            searching = false
            showsSmaller = false
        }
    }

    /// The folder the toolbar acts on: the one shown.
    private var current: String? { state.storage.opening?.path ?? state.storage.path }

    // MARK: Toolbar (A13)

    /// `Find Large Files` as a text button and `Scan again`; `Clean Inside …` is the hero's forward button.
    @ViewBuilder private func controls(_ shown: FfiStorageReport?) -> some View {
        if let path = current, shown != nil, let entry = scope(for: path, opaque: false),
           let row = entry.rows.first(where: { $0.tool == .largeFiles }) {
            LookButton(title: LargeFilesEntry.toolbarTitle, height: LookToolbarLayout.control) { run(row.tool, path) }
                .disabled(!row.enabled)
                .help(row.help ?? (entry.explains ? entry.label : "Find large files in this folder"))
        }
        if shown != nil {
            let storage = state.storage
            LookButton(title: "Scan again", height: LookToolbarLayout.control) { storage.scanAgain() }
                .disabled(storage.scanBlocked || storage.isScanning).help(storage.scanHeldReason ?? "Scan this folder again")
        }
    }

    private func menu(_ shown: FfiStorageReport?) -> [LookMenuItem] {
        let storage = state.storage
        let free = !storage.scanBlocked && !storage.isScanning
        var items: [LookMenuItem] = []
        if shown != nil {
            items.append(LookMenuItem(title: searching ? "Close Search" : "Search Folders") {
                searching.toggle()
                if !searching { query = "" }
            })
        }
        if storage.lastRequestedPath == nil || shown == nil {
            items.append(storage.lastRequestedPath == nil
                ? LookMenuItem(title: "Scan Home Folder", enabled: free) { storage.scan(NSHomeDirectory()) }
                : LookMenuItem(title: "Scan Again", enabled: free) { storage.scanAgain() })
        }
        items.append(LookMenuItem(title: "Choose Folder…", enabled: !storage.scanBlocked) { StorageFolderPicker.choose(then: storage) })
        if let shown, shown.skippedCount > 0, let permissions {
            items.append(LookMenuItem(title: "\(PermissionCopy.scanWarningAction)…") { StorageReview.permissions(permissions) })
        }
        return items
    }

    /// Smart Clean, Large Files and Duplicates on `path`, each only where its page is in the sidebar (FS4, FS5); nil for a file.
    private func scope(for path: String, opaque: Bool) -> FolderScopeEntry? {
        var held: [FolderScopeEntry.Tool: String?] = [:]
        if state.listedScreens.contains(.smartClean) { held[.smartClean] = .some(state.smartCleanFolderHeldReason) }
        if state.listedScreens.contains(.largeFiles) { held[.largeFiles] = .some(state.largeFilesFolderHeldReason) }
        if state.listedScreens.contains(.duplicates) { held[.duplicates] = .some(state.duplicatesFolderHeldReason) }
        return FolderScopeEntry.of(path: path, isDirectory: true, opaque: opaque, held: held)
    }

    private func run(_ tool: FolderScopeEntry.Tool, _ path: String) {
        switch tool {
        case .smartClean: state.openSmartClean(folder: path, fromStorage: true)
        case .largeFiles: state.openLargeFiles(folder: path, fromStorage: true)
        case .duplicates: state.openDuplicates(folder: path, fromStorage: true)
        }
    }

    private static let reads = "TinySift adds up folder sizes so you can find what is large. Open a folder to measure it."
    private static let progressWidth: CGFloat = 240

    // MARK: Hero

    private func folderName(_ report: FfiStorageReport) -> String { current.map { StorageState.displayName($0) } ?? report.root.name }

    /// The folder's total, its largest folders as the strip in the disk-space blue, and `Clean Inside …` at the row's right end.
    private func folderHero(_ report: FfiStorageReport) -> some View {
        let name = folderName(report)
        let cells = StorageRows.cells(for: report)
        let parts = cells.filter { $0.node != nil && !$0.opaque }.prefix(3).map {
            LookSteps.Part(name: $0.name, value: Double($0.bytes))
        }
        let named = parts.reduce(0) { $0 + $1.value }
        let steps = LookSteps(parts: Array(parts), tones: .diskSpace,
                              rest: LookSteps.Part(name: "Other", value: max(0, Double(report.root.bytes) - named)))
        let figure = CleanFigure(bytes: report.root.bytes)
        let items = report.root.children.count
        let clean = current.flatMap { scope(for: $0, opaque: false) }?.rows.first { $0.tool == .smartClean }
        return VStack(alignment: .leading, spacing: Theme.Space.s2) {
            HStack(spacing: Theme.LookSize.captionGap) {
                LookItemIcon(name: name, directory: true, size: Theme.LookSize.rowMark)
                Text(name).lineLimit(1)
                Spacer(minLength: Theme.Space.s2)
                if searching {
                    LookFilterField(text: $query, prompt: "Search in \(name)").frame(width: Theme.LookSize.crumbSearch)
                }
            }
            .font(.scaled(.second)).foregroundStyle(Theme.Look.ink3)
            .frame(height: Theme.LookSize.smallControl)
            HStack(alignment: .center, spacing: Theme.Space.s3) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                    LookSmartCleanFigure(figure: figure, step: .hero)
                    Text("in \(items) \(items == 1 ? "item" : "items")").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(name), \(figure.spoken), \(items) items")
                Spacer(minLength: Theme.Space.s3)
                if let path = current, let clean {
                    LookHeroForwardButton(title: "Clean Inside \(name)…", symbol: "xmark.bin", enabled: clean.enabled,
                                          help: clean.help ?? "Smart Clean inside this folder",
                                          tile: Theme.Look.pageTile(.storage)) { run(.smartClean, path) }
                }
            }
            LookSteppedBar(steps: steps, format: LookSmartCleanResults.bytes, height: Theme.LookSize.storageBar, spoken: "Largest folders")
        }
        .padding(.leading, Theme.Space.s2)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: The list

    private func list(_ report: FfiStorageReport) -> some View {
        let storage = state.storage
        let typed = !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let cells = typed || showsSmaller ? StorageRows.everyCell(for: report) : StorageRows.cells(for: report)
        let rows = LookStorageList.rows(cells, order: order, query: query)
        let whole = Double(max(report.root.bytes, 1))
        let name = folderName(report)
        return VStack(spacing: 0) {
            LookStorageColumns(order: $order)
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    LazyVStack(spacing: 0) {
                        if rows.isEmpty {
                            Text(query.isEmpty ? "Nothing inside this folder was counted." : "No matches in \(name)")
                                .font(.scaled(.base)).foregroundStyle(Theme.Look.ink3)
                                .frame(maxWidth: .infinity, minHeight: Theme.LookSize.folderRow * 2)
                        }
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, cell in
                            let loading = storage.opening != nil && cell.node?.path == storage.path
                            LookStorageFolderRow(state: state, cell: cell, share: Double(cell.bytes) / whole, striped: index.isMultiple(of: 2),
                                                 loading: loading, waiting: storage.opening != nil && !loading,
                                                 scope: cell.node.flatMap { $0.isDirectory ? scope(for: $0.path, opaque: cell.opaque) : nil },
                                                 open: open, showSmaller: !showsSmaller && StorageRows.foldsEntries(report) ? { showsSmaller = true } : nil,
                                                 run: run)
                                .id(cell.id)
                        }
                    }
                    .padding(.vertical, Theme.Space.s1)
                }
                .scrollIndicators(.automatic)
                .onChange(of: state.storageLevels.lit) { _, lit in
                    if let lit, rows.contains(where: { $0.id == lit.row }) { proxy.scrollTo(lit.row) }
                }
            }
            if report.otherVolumeCount > 0 {
                let count = report.otherVolumeCount
                Text("\(count.formatted()) \(count == 1 ? "volume is" : "volumes are") mounted inside and \(count == 1 ? "was" : "were") not entered; \(count == 1 ? "its size is" : "their sizes are") not counted here.")
                    .font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Theme.Space.s2).padding(.vertical, Theme.Space.s2)
            }
        }
        .padding(.horizontal, Theme.Space.s2).padding(.bottom, Theme.Space.s1)
        .lookCard()
        .accessibilityElement(children: .contain).accessibilityLabel("Folders")
    }

    /// A folder opens at once when a finished scan kept what is inside it, otherwise as a scan shown on its row (`[I 51]`).
    private func open(_ cell: StorageCell) {
        guard cell.canScanInside, let node = cell.node, !state.storage.scanBlocked else { return }
        state.storage.drillDown(into: node)
    }

    // MARK: States with no list

    @ViewBuilder private var hero: some View {
        let storage = state.storage
        let again = LookFolderAction(title: storage.lastRequestedPath == nil ? "Scan Home Folder" : "Scan Again", symbol: "arrow.clockwise",
                                     enabled: !storage.scanBlocked, help: storage.scanHeldReason) {
            if storage.lastRequestedPath == nil { storage.scan(NSHomeDirectory()) } else { storage.scanAgain() }
        }
        switch storage.phase {
        case .idle:
            if let ask = ScanAccessAsk.of(permissions, pending: .storageHome, scan: { _ = storage.scan(NSHomeDirectory()) }) {
                LookMessageCard(symbol: AppState.Screen.storage.icon, tint: Theme.Look.ink3, title: "See which folders take space",
                                text: Self.reads, actions: []) {
                    ScanAccessAskButtons(ask: ask, blockedReason: storage.scanHeldReason)
                }
            } else {
                LookMessageCard(symbol: AppState.Screen.storage.icon, tint: Theme.Look.ink3, title: "See which folders take space",
                                text: Self.reads, actions: [again]) { EmptyView() }
            }
        case .scanning:
            LookMessageCard(symbol: "magnifyingglass", tint: Theme.Look.ink3, title: "Scanning folders…", text: "Sizes arrive when every folder is read.",
                            caption: "Stopping keeps no partial result.",
                            actions: [LookFolderAction(title: "Stop", symbol: "stop.fill") { storage.cancel() }]) {
                LookBar(share: storage.dial?.fraction).frame(width: Self.progressWidth)
            }
        case .cancelled:
            LookMessageCard(symbol: "minus.circle", tint: Theme.Look.ink3, title: "Scan stopped", actions: [again]) { EmptyView() }
        case .failed(let message):
            if message == StorageState.busyMessage {
                LookMessageCard(symbol: "info.circle", tint: Theme.Look.ink2, title: "Another operation is running",
                                text: "Nothing was scanned. Scan again when it finishes.", actions: [again]) { EmptyView() }
            } else if PermissionCopy.deniesAccess(message) {
                LookMessageCard(symbol: "lock.fill", tint: Theme.Look.warning, title: PermissionCopy.folderUnavailableTitle,
                                text: PermissionCopy.folderUnavailableText,
                                actions: (permissions.map { permissions in
                                    [LookFolderAction(title: PermissionCopy.scanWarningAction, symbol: "lock.open", tint: Theme.Look.warning) {
                                        permissions.showGuide(.fullDiskAccess)
                                    }]
                                } ?? []) + [again]) { EmptyView() }
            } else {
                LookMessageCard(symbol: "xmark.octagon.fill", tint: Theme.Look.critical, title: "The scan couldn’t finish",
                                text: "“\(StorageState.failureDetail(message))” Nothing from the unfinished scan is shown.", actions: [again]) { EmptyView() }
            }
        case .loaded:
            EmptyView()
        }
    }
}

/// One row of a folder (A13): the Finder icon, the name, a lock when part of it could not be read, its share of the folder, the size
/// (`at least` when it is a floor), the hover icons in a slot every row keeps, and `›` on a folder that opens. The whole row of a folder
/// opens it; while its scan runs the row shows the progress and Stop, and the other rows wait.
struct LookStorageFolderRow: View {
    let state: AppState
    let cell: StorageCell
    let share: Double
    let striped: Bool
    let loading: Bool
    let waiting: Bool
    /// Smart Clean and Large Files on this folder; nil for a file.
    let scope: FolderScopeEntry?
    let open: (StorageCell) -> Void
    var showSmaller: (() -> Void)?
    let run: (FolderScopeEntry.Tool, String) -> Void
    @State private var hovering = false
    @Environment(\.permissions) private var permissions
    @Environment(\.lookStorageSearchOpen) private var searchOpen

    var body: some View {
        let grouped = cell.node == nil
        let face = HStack(spacing: Theme.Space.s3) {
            HStack(spacing: Theme.Space.s2) {
                Group {
                    if grouped { Color.clear } else { LookItemIcon(name: cell.name, directory: cell.node?.isDirectory ?? true, size: Theme.LookSize.rowMark) }
                }
                .frame(width: Theme.LookSize.rowMark, height: Theme.LookSize.rowMark)
                Text(cell.name).font(.scaled(.base)).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(grouped ? Theme.Look.ink3 : Theme.Look.ink)
                if cell.node?.unreadable == true {
                    Image(systemName: "lock.fill").font(.icon(.micro)).foregroundStyle(Theme.Look.warning).help("Part of this folder could not be read")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            LookBar(share: share).frame(width: Theme.LookSize.tableBarWidth).opacity(grouped ? 0 : 1)
            size.frame(minWidth: Theme.LookSize.storageSize, alignment: .trailing)
            // The slot keeps its width on every row, the smaller items' row included, so the sizes stay in one column.
            Color.clear.frame(width: LookStorageItemRow.actionsWidth, height: 1).overlay(alignment: .trailing) { actions }
            Image(systemName: grouped && showSmaller != nil ? "chevron.down" : "chevron.right")
                .font(.icon(.micro, weight: .semibold)).foregroundStyle(Theme.Look.ink3)
                .frame(width: Theme.Space.s3).opacity(cell.canScanInside || (grouped && showSmaller != nil) ? 1 : 0).accessibilityHidden(true)
        }
        .padding(.leading, Theme.Space.s2 + LookLegend.dot + Theme.Space.s3).padding(.trailing, Theme.Space.s2)
        .frame(height: Theme.LookSize.folderRow)
        .background {
            let shape = RoundedRectangle(cornerRadius: Theme.Radius.listRow)
            if hovering && (cell.canScanInside || showSmaller != nil) { shape.fill(Theme.Look.hover) } else if striped { shape.fill(Theme.Look.stripe) }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .storageLit(state.storageLevels, id: cell.id)
        .help(cell.node.map { ($0.path as NSString).abbreviatingWithTildeInPath } ?? "")
        .opacity(waiting ? LookRing.dim : 1)
        .allowsHitTesting(!waiting)
        .contextMenu { if let node = cell.node { menu(node) } }
        Group {
            if grouped, let showSmaller {
                face.statsActivatable(cornerRadius: Theme.Radius.listRow, action: showSmaller).handCursor()
                    .accessibilityAddTraits(.isButton).accessibilityHint("Shows these items")
            } else if cell.canScanInside, !loading {
                face.statsActivatable(cornerRadius: Theme.Radius.listRow) { open(cell) }.handCursor()
                    .accessibilityAddTraits(.isButton).accessibilityAction(named: "Open") { open(cell) }
            } else {
                face
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([cell.name, StorageText.size(of: cell), cell.node?.unreadable == true ? "some contents could not be read" : nil]
            .compactMap { $0 }.joined(separator: ", "))
    }

    private var size: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
            if cell.opaque && cell.bytes == 0 {
                Text("Could not be read").font(.scaled(.base)).foregroundStyle(Theme.Look.ink3)
            } else {
                if cell.lowerBound { Text("at least").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3) }
                Text(ResourceFormat.fileBytes(cell.bytes)).font(.scaled(.base, .value)).numerals()
                    .foregroundStyle(cell.node == nil ? Theme.Look.ink3 : Theme.Look.ink)
            }
        }
        .lineLimit(1).fixedSize()
    }

    /// A13: a file's Quick Look and Reveal in Finder, a folder's Reveal, an unreadable folder's permission guide; on hover only, in a slot
    /// every row keeps. While this folder's scan runs: its progress and Stop.
    @ViewBuilder private var actions: some View {
        if loading {
            HStack(spacing: Theme.Space.s2) {
                ProgressView(value: state.storage.dial?.fraction ?? 0).progressViewStyle(.circular).controlSize(.mini)
                    .accessibilityLabel("Reading folder sizes")
                LookButton(title: "Stop", height: Theme.LookSize.smallControl) { state.storage.cancel() }.keyboardShortcut(.cancelAction)
            }
        } else if let node = cell.node {
            HStack(spacing: 0) {
                if node.unreadable || cell.opaque, let permissions {
                    LookRowIcon(symbol: "lock.shield", label: "\(PermissionCopy.scanWarningAction)…", tint: Theme.Look.warning) {
                        StorageReview.permissions(permissions)
                    }
                } else if !node.isDirectory {
                    LookRowIcon(symbol: "eye", label: "Quick Look") { Finder.existing(node.path).map { QuickLookPanel.shared.show($0) } }
                }
                LookRowIcon(symbol: "folder", label: "Reveal in Finder") { Finder.existing(node.path).map(Finder.reveal) }
            }
            .opacity(hovering ? 1 : 0)
        }
    }

    @ViewBuilder private func menu(_ node: FfiSpaceNode) -> some View {
        let path = node.path
        if node.isDirectory { Button("Open in Finder") { Finder.existing(path).map(Finder.open(folder:)) } }
        Button("Quick Look") { Finder.existing(path).map { QuickLookPanel.shared.show($0) } }
        Button("Reveal in Finder") { Finder.existing(path).map(Finder.reveal) }
        Button("Copy Path") { Finder.copy(path) }
        if let scope {
            Divider()
            ForEach(Array(scope.rows.enumerated()), id: \.offset) { _, row in
                Button(row.tool == .smartClean ? "Clean Inside This Folder" : FolderScopeCopy.findLargeFilesHere) { run(row.tool, path) }
                    .disabled(!row.enabled)
            }
        }
    }
}

private struct LookStorageSearchOpenKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    var lookStorageSearchOpen: Bool {
        get { self[LookStorageSearchOpenKey.self] }
        set { self[LookStorageSearchOpenKey.self] = newValue }
    }
}
