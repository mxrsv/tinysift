import AppKit
import SwiftUI
import TinyEngine

// Storage Explorer's toolbar and body heroes (LV-P1, LV-B1, LV-B4, LV-C1;
// items 22, 36, 38 to 41). Mock, page `storage`: the toolbar
// (`Find Large Files`, `Search Folders`, `MORE`) and `emptyBox`/`hero0` (a state is one icon, a title and its actions in the body).
// `LookStoragePage` draws these, so nothing here changes what a state says or what a button does: the words and the actions are the
// page's own (`scanHome`, `chooseFolder`, `again`, `menu`).
//
// Public API (on `LookStoragePage`)
//   toolbar(capacity:shown:)      the page toolbar: `Storage Explorer` and the disk's state, `Find large files`, `Search Folders`, the ⋯
//                                 menu, and the one filled button `Scan Home Folder` before any scan (item 38)
//   hero                          the state that shows no list: idle (the stage's text), scanning with `Stop` in the body, stopped, busy,
//                                 refused by macOS and failed (item 39), each with a neutral icon and the state colour only where it is one

extension LookStoragePage {
    // MARK: Toolbar

    func toolbar(capacity: LookCapacity, shown: FfiStorageReport?) -> some View {
        let unread = shown?.skippedCount ?? 0
        return LookPageToolbar(title: AppState.Screen.storage.navigationTitle, status: LookStorageStatus.of(capacity, unread: unread),
                               menu: v2Menu(shown), primary: primary(shown: shown)) {
            // R3: the guide left of `Find Large Files`, also beside a disk's own pill, where it has something to do (R8).
            if unread > 0, let permissions, UnreadAccess(permissions.observation(.fullDiskAccess)).offersReview {
                ReviewPermissionsButton(permissions: permissions)
            }
            if largeFilesListed {
                LookButton(title: LargeFilesEntry.toolbarTitle, height: LookToolbarLayout.control) { state.openLargeFiles() }
                    .help("Open Large Files")
            }
            if shown != nil {
                LookIconButton(symbol: searching ? "xmark" : "magnifyingglass", label: searching ? "Close search" : "Search Folders",
                               boxed: true, height: LookToolbarLayout.control) {
                    searching.toggle()
                    if !searching { query = "" }
                }
                .help(searching ? "Close search" : "Search Folders")
            }
            // R7: before the first scan after a skipped permission step, `Scan Without It` last among the controls, nearest the primary's
            // `Allow Full Disk Access` (only ⋯ sits between them).
            if let ask = accessAsk(shown: shown) {
                LookButton(title: PermissionCopy.scanWithoutIt, height: LookToolbarLayout.control, action: ask.scanWithout)
                    .disabled(state.storage.scanBlocked).help(state.storage.scanHeldReason ?? "")
                    .accessibilityLabel(PermissionCopy.scanWithoutItSpoken)
            }
        }
    }

    /// Item 38: before any scan the page's one filled button starts it. Every other state has none (LV-B1): the heroes carry their
    /// own quiet `Scan Again`.
    private func primary(shown: FfiStorageReport?) -> LookToolbarPrimary? {
        if showsDisk { return diskPrimary() }
        let storage = state.storage
        guard shown == nil, storage.phase == .idle else { return nil }
        if let ask = accessAsk(shown: shown) {
            return LookToolbarPrimary(title: PermissionCopy.allowFullDisk, enabled: true, help: nil, action: ask.allow)
        }
        return LookToolbarPrimary(title: "Scan Home Folder", symbol: "magnifyingglass", enabled: !storage.scanBlocked, help: storage.scanHeldReason) {
            storage.scan(NSHomeDirectory())
        }
    }

    /// R7's pair in place of `Scan Home Folder`, the page's first scan, while the question stands; nil otherwise.
    private func accessAsk(shown: FfiStorageReport?) -> ScanAccessAsk? {
        guard !showsDisk, shown == nil, state.storage.phase == .idle else { return nil }
        let storage = state.storage
        return ScanAccessAsk.of(permissions, pending: .storageHome) { _ = storage.scan(NSHomeDirectory()) }
    }

    /// Item 40: the ⋯ holds Scan Again, Choose Folder… and, when something could not be read, the permission guide. Before any scan
    /// `Scan Home Folder` is the toolbar's button, so the menu keeps only `Choose Folder…`.
    private func v2FolderMenu(_ report: FfiStorageReport?) -> [LookMenuItem] {
        let storage = state.storage
        guard storage.lastRequestedPath != nil else {
            return [LookMenuItem(title: "Choose Folder…", enabled: !storage.scanBlocked) { StorageFolderPicker.choose(then: storage) }]
        }
        return menu(report)
    }

    private func v2Menu(_ report: FfiStorageReport?) -> [LookMenuItem] {
        if showsDisk { return diskMenu() }
        return [wholeDiskItem] + v2FolderMenu(report)
    }

    // MARK: Heroes

    @ViewBuilder var hero: some View {
        let storage = state.storage
        switch storage.phase {
        case .idle:
            let used = storage.diskCapacity.flatMap(StorageState.usedBytes)
            LookMessageCard(symbol: AppState.Screen.storage.icon, tint: Theme.Look.ink3,
                            title: used.map { "See which folders hold the other \(ResourceFormat.fileBytes($0))" } ?? "See what takes space",
                            text: LookStorageLayout.reads, actions: []) { EmptyView() }
        case .scanning:
            LookMessageCard(symbol: "magnifyingglass", tint: Theme.Look.ink3, title: "Scanning folders…", text: "Sizes arrive when every folder is read.",
                            caption: "Stopping keeps no partial result.",
                            actions: [LookFolderAction(title: "Stop", symbol: "stop.fill") { storage.cancel() }]) {
                LookBar(share: storage.dial?.fraction).frame(width: LookStorageLayout.progressWidth)
            }
        case .cancelled:
            LookMessageCard(symbol: "minus.circle", tint: Theme.Look.ink3, title: "Scan stopped", actions: [again]) { EmptyView() }
        case .failed(let message):
            failedHero(message)
        case .loaded:
            EmptyView()
        }
    }

    /// Three outcomes, in these words: another operation holds the gate, macOS refused the folder, or the scan
    /// failed. A refusal is orange and a failure red because they are states; the gate is not one, so its icon is neutral.
    @ViewBuilder private func failedHero(_ message: String) -> some View {
        let busy = message == StorageState.busyMessage
        let refused = !busy && PermissionCopy.deniesAccess(message)
        if busy {
            LookMessageCard(symbol: "info.circle", tint: Theme.Look.ink2, title: "Another operation is running",
                            text: "Nothing was scanned. Scan again when it finishes.", actions: [again]) { EmptyView() }
        } else if refused {
            let guide = permissions.map { permissions in
                LookFolderAction(title: PermissionCopy.scanWarningAction, symbol: "lock.open", tint: Theme.Look.warning) { permissions.showGuide(.fullDiskAccess) }
            }
            LookMessageCard(symbol: "lock.fill", tint: Theme.Look.warning, title: PermissionCopy.folderUnavailableTitle,
                            text: PermissionCopy.folderUnavailableText, actions: (guide.map { [$0] } ?? []) + [again]) { EmptyView() }
        } else {
            LookMessageCard(symbol: "xmark.octagon.fill", tint: Theme.Look.critical, title: "The scan couldn’t finish",
                            text: "“\(StorageState.failureDetail(message))” Nothing from the unfinished scan is shown.",
                            actions: [again, chooseFolder]) { EmptyView() }
        }
    }
}
