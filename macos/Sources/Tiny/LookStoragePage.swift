import AppKit
import SwiftUI
import TinyEngine

/// The new Storage (section 3.6), the screen's page: the toolbar
/// with the page menu; the summary card over the folder list (its first line the breadcrumb) beside the detail card of the
/// picked row, split as Applications (NL-U13, NL-U15). The page never scrolls: the list scrolls inside its card and the detail card's
/// facts inside it (NL-U42). It reads and acts through `StorageState` as the old page does: opening it never scans, every scan is a
/// click (NL-F54), and nothing here moves or deletes a file (NL-F53).
struct LookStoragePage: View {
    let state: AppState
    /// The picked row's path (DS65); the first row while nothing listed is picked.
    @State var picked: String?
    /// The disk level's picked row (WF9); its default follows the result.
    @State var diskPicked: String?
    /// The column titles' order (item 22).
    @State private var order = LookStorageOrder()
    @State var query = ""
    @State var searching = false
    /// A scene opens the page with `Search Folders` already open (UR-E1); the running app never sets it.
    @Environment(\.lookStorageSearchOpen) private var searchOpen
    /// The grouped `N smaller items` row was opened: every entry of this folder is listed. Back to folded in another folder.
    @State private var showsSmaller = false
    @Environment(\.permissions) var permissions

    var body: some View {
        let storage = state.storage
        let shown = storage.report ?? storage.opening?.report
        let cells = shown.map(StorageRows.cells(for:)) ?? []
        // A search looks through every entry of the folder, and the opened grouped row lists them: never only the rows that fit folded.
        let typed = !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let listed = (typed || showsSmaller ? shown.map(StorageRows.everyCell(for:)) : nil) ?? cells
        let rows = LookStorageList.rows(listed, order: order, query: query)
        // Smart Clean's `Back to Storage Explorer` (folder-scope FS14) picks the folder it cleaned until the user picks another row.
        let pick = LookStorageList.picked(picked ?? state.storagePick, in: rows)
        let capacity = LookCapacity(capacity: storage.capacity, report: shown, cells: cells, sameVolume: storage.reportSharesStartupVolume)
        VStack(alignment: .leading, spacing: 0) {
            toolbar(capacity: capacity, shown: showsDisk ? nil : shown)
            // Mock diff S9: over a list the summary leads the list's column, beside the detail panel; before one it stands alone.
            // The disk's level draws its own summary (D9).
            if shown == nil, !showsDisk { summary(capacity) }
            Group {
                if showsDisk {
                    diskLevel()
                } else if let shown {
                    columns(shown, rows: rows, pick: pick, capacity: capacity)
                } else {
                    hero
                }
            }
            .padding(.top, LookFrame.gap)
        }
        .padding(.horizontal, LookFrame.side).padding(.bottom, LookFrame.bottom)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .lookSurface(.panel)
        .onChange(of: searchOpen, initial: true) { if searchOpen { searching = true } }
        // Another folder on screen: the search was for the last one.
        .onChange(of: storage.path) {
            query = ""
            searching = false
            showsSmaller = false
        }
    }

    // MARK: A scanned folder

    private func summary(_ capacity: LookCapacity) -> some View {
        LookStorageSummaryCard(capacity: capacity, diskName: capacity.total == nil ? nil : state.storage.diskCapacity.map(StorageState.diskTitle))
    }

    private func columns(_ report: FfiStorageReport, rows: [StorageCell], pick: StorageCell?, capacity: LookCapacity) -> some View {
        let storage = state.storage
        let current = storage.opening?.path ?? storage.path ?? report.root.path
        let crumbs = LookCrumb.trail(root: storage.scanRoot ?? current, current: current,
                                     disk: storage.diskCapacity.map(StorageState.diskTitle) ?? "Startup disk", diskOpens: true)
        return GeometryReader { geometry in
            HStack(alignment: .top, spacing: LookFrame.columns) {
                VStack(spacing: LookFrame.gap) {
                    summary(capacity)
                    LookFolderList(rows: rows, picked: pick?.id, opening: storage.opening == nil ? nil : storage.path, storage: storage,
                                   empty: query.isEmpty ? "Nothing inside this folder was counted." : "No matches in \(crumbs.last?.name ?? "this folder")",
                                   otherVolumes: report.otherVolumeCount, pick: { picked = $0.id; state.storagePick = nil }, open: open,
                                   showSmaller: !showsSmaller && StorageRows.foldsEntries(report) ? { showsSmaller = true } : nil,
                                   order: $order) {
                        LookCrumbCard(crumbs: crumbs, query: $query, searching: $searching) { path in
                            // The disk's crumb is the breakdown (D9); the others reopen their folder.
                            if crumbs.first?.path == path, crumbs.first?.kind == .disk { showDisk() } else { storage.reopen(path) }
                        }
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
                Group {
                    if let pick, let detail = LookFolderDetail(pick) {
                        LookFolderDetailCard(detail: detail, actions: actions(for: pick), folderOptions: folderOptions(for: pick))
                    } else {
                        Color.clear
                    }
                }
                .frame(width: LookStorageLayout.detailWidth(in: geometry.size.width))
            }
        }
    }

    /// `[I 51]`: a folder opens at once when a finished scan kept what is inside it, otherwise as a scan of it (the old page's rule).
    private func open(_ cell: StorageCell) {
        guard cell.canScanInside, let node = cell.node else { return }
        picked = nil
        state.storagePick = nil
        state.storage.drillDown(into: node)
    }

    /// NL-F53: a folder's `Open in Finder`, `Quick Look`, `Find Large Files Here`; a file's `Reveal in Finder`, `Quick Look`. A folder part of
    /// which could not be read adds the app's permission guide, as the old row did.
    private func actions(for cell: StorageCell) -> [LookFolderAction] {
        guard let node = cell.node else { return [] }
        let path = node.path
        let quickLook = LookFolderAction(title: "Quick Look", symbol: "eye") { if let path = Finder.existing(path) { QuickLookPanel.shared.show(path) } }
        guard node.isDirectory else {
            return [LookFolderAction(title: "Reveal in Finder", symbol: "folder") { Finder.existing(path).map(Finder.reveal) }, quickLook]
        }
        var list = [LookFolderAction(title: "Open in Finder", symbol: "folder") { Finder.existing(path).map(Finder.open(folder:)) }, quickLook]
        // Large Files on this folder is a row of `Clean inside this folder` (`folderOptions(for:)`).
        if node.unreadable, let permissions {
            list.append(LookFolderAction(title: "\(PermissionCopy.scanWarningAction)…", symbol: "lock.open", tint: Theme.Look.warning) { StorageReview.permissions(permissions) })
        }
        return list
    }

    /// `Clean inside this folder` (FS4, FS5), for a folder: Smart Clean and Large Files
    /// on this folder, each row only where its page is in the sidebar. Outside the home both dim and the label says why; a folder macOS
    /// did not let TinySift open, or a scan holding the slot, dims a row and its tooltip says why.
    private func folderOptions(for cell: StorageCell) -> LookFolderOptions? {
        guard let node = cell.node else { return nil }
        var held: [FolderScopeEntry.Tool: String?] = [:]
        if state.listedScreens.contains(.smartClean) { held[.smartClean] = .some(state.smartCleanFolderHeldReason) }
        if largeFilesListed { held[.largeFiles] = .some(state.largeFilesFolderHeldReason) }
        guard let entry = FolderScopeEntry.of(path: node.path, isDirectory: node.isDirectory, opaque: cell.opaque, held: held) else { return nil }
        let path = node.path
        let options = entry.rows.map { row in
            LookFolderOption(tool: row.tool, enabled: row.enabled, help: row.help) {
                switch row.tool {
                case .smartClean: state.openSmartClean(folder: path, fromStorage: true)
                case .largeFiles: state.openLargeFiles(folder: path, fromStorage: true)
                }
            }
        }
        return LookFolderOptions(label: entry.label, explains: entry.explains, note: entry.note, options: options)
    }

    // MARK: Actions the states offer (NL-F85, `[I 49]`)

    var scanHome: LookFolderAction {
        let storage = state.storage
        return LookFolderAction(title: "Scan Home Folder", symbol: "magnifyingglass", enabled: !storage.scanBlocked, help: storage.scanHeldReason) {
            storage.scan(NSHomeDirectory())
        }
    }

    var chooseFolder: LookFolderAction {
        let storage = state.storage
        return LookFolderAction(title: "Choose Folder…", symbol: "folder", enabled: !storage.scanBlocked, help: storage.scanHeldReason) {
            StorageFolderPicker.choose(then: storage)
        }
    }

    /// After a stop or a failure: the same folder again, or Home when nothing was asked yet.
    var again: LookFolderAction {
        let storage = state.storage
        guard storage.lastRequestedPath != nil else { return scanHome }
        return LookFolderAction(title: "Scan Again", symbol: "arrow.clockwise", enabled: !storage.scanBlocked, help: storage.scanHeldReason) {
            storage.scanAgain()
        }
    }

    /// `[I 10]`: the page menu holds the old page's actions: scan again (or scan Home before any scan), choose another folder, and the
    /// permission guide when something could not be read.
    func menu(_ report: FfiStorageReport?) -> [LookMenuItem] {
        let storage = state.storage
        let free = !storage.scanBlocked && !storage.isScanning
        var items = [storage.lastRequestedPath == nil
            ? LookMenuItem(title: "Scan Home Folder", enabled: free) { storage.scan(NSHomeDirectory()) }
            : LookMenuItem(title: "Scan Again", enabled: free) { storage.scanAgain() },
            LookMenuItem(title: "Choose Folder…", enabled: !storage.scanBlocked) { StorageFolderPicker.choose(then: storage) }]
        if let report, report.skippedCount > 0, let permissions {
            items.append(LookMenuItem(title: "\(PermissionCopy.scanWarningAction)…") { StorageReview.permissions(permissions) })
        }
        return items
    }

    /// Large Files is a page of the sidebar; hidden from it, the page's two ways there are not drawn.
    var largeFilesListed: Bool { state.listedScreens.contains(.largeFiles) }
}

/// Storage's proportions and fixed words.
enum LookStorageLayout {
    /// The mock's title; the sidebar keeps `Storage Explorer`.
    static let title = "Storage"
    /// The list column beside the detail card (NL-U13, as Applications).
    static let split: CGFloat = 1.95
    static let progressWidth: CGFloat = 240
    static let reads = "TinySift adds up folder sizes so you can find what is large. Opening this screen never starts a scan, and Storage Explorer only reads: it moves and deletes nothing."
    /// Folder-scope FS5: one sentence for both tools.
    static let homeOnly = FolderScopeCopy.homeOnly

    /// The detail card's width in a row `width` wide: its share at 1.95 : 1, never under the card's minimum (NL-U13).
    static func detailWidth(in width: CGFloat) -> CGFloat {
        max(LookDetailCard<EmptyView, EmptyView>.minimumWidth, (width - LookFrame.columns) / (split + 1))
    }
}

private struct LookStorageSearchOpenKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    var lookStorageSearchOpen: Bool {
        get { self[LookStorageSearchOpenKey.self] }
        set { self[LookStorageSearchOpenKey.self] = newValue }
    }
}
