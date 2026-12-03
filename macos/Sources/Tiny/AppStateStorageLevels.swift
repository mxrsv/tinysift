import Foundation
import TinyEngine

/// Opens Storage levels and handles Back and crumb navigation.
extension AppState {
    var showsApplications: Bool { screen == .storage && storageLevels.current == .applications }

    /// Opens `level` one step below the level shown (a row of the breakdown, a group's folder). Applications' update mark counts as
    /// seen when its level opens (A8 Inferred, UP5).
    func openStorageLevel(_ level: StorageLevel) {
        storageLevels.open(level)
        if level == .applications { markSeen(.apps) }
    }

    /// An `.apps` opener (Overview, the menu bar popover, an update notice, Search): Storage at its Applications level.
    func openApplicationsLevel() {
        cancelPendingStorageFolder()
        storageLevels.reset(to: .applications)
        markSeen(.apps)
    }

    /// A folder item of a group's level (A12): a folder a finished scan kept opens at once; another is scanned first, its row showing the
    /// progress while the group's list stays, and the folder's level opens when the scan lands (`storageFolderSettled`).
    func openStorageFolder(_ path: String) {
        guard !storage.scanBlocked, !storage.isScanning else { return }
        storagePendingFolder = path
        storage.openFolder(path)
        storageFolderSettled()
    }

    /// A folder scan was asked for (`StorageState.onFolder`): the folder level opens unless a group's row is showing that scan in place.
    func storageFolderAsked() {
        guard storagePendingFolder == nil else { return }
        storageLevels.open(.folder)
    }

    /// The scan a group's row was showing ended: its folder opens on a result or a failure; a stop leaves the group's list as it was.
    func storageFolderSettled() {
        guard let pending = storagePendingFolder, !storage.isScanning else { return }
        storagePendingFolder = nil
        guard screen == .storage, case .group = storageLevels.current, pending == storage.lastRequestedPath else { return }
        switch storage.phase {
        case .loaded(_, let path) where path == pending: storageLevels.open(.folder)
        case .failed: storageLevels.open(.folder)
        default: break
        }
    }

    /// One level up (A11): inside a folder, its parent until the folder level's root, then the level above; the row just left is lit.
    func storageBack() {
        guard let level = storageLevels.current else { return }
        // A group's row showing a folder's scan: leaving the group stops it.
        if storagePendingFolder != nil { leaveFolderScan() }
        if level == .folder {
            // A folder being opened by a scan: Stop shows the folder it was opened from again, which is one level up.
            if storage.isScanning {
                let fromShown = storage.opening != nil
                storage.cancel()
                if fromShown { return }
            }
            if let path = storage.path ?? storage.lastRequestedPath, let root = storage.scanRoot, path != root, StorageState.contains(root, path) {
                storage.reopen((path as NSString).deletingLastPathComponent)
                storageLevels.light(path)
                return
            }
        }
        storageLevels.back(lighting: StorageLevels.row(of: level, folder: storage.scanRoot))
    }

    /// The crumb (A11): the disk, each level, and inside a folder each folder from the level's root.
    var storageCrumbs: [StorageCrumb] {
        let disk = storage.diskCapacity.map(StorageState.diskTitle) ?? "Startup disk"
        let folders = storageLevels.current == .folder ? storage.crumbs : []
        return StorageCrumb.trail(disk: disk, stack: storageLevels.stack, folders: folders)
    }

    /// A crumb step clicked: several levels up at once, the row of the level left lit on the one shown.
    func openStorageCrumb(_ crumb: StorageCrumb) {
        let stack = storageLevels.stack
        switch crumb.target {
        case .top:
            guard let first = stack.first else { return }
            leaveFolderScan()
            storageLevels.pop(to: 0, lighting: StorageLevels.row(of: first, folder: storage.scanRoot))
        case .level(let depth):
            guard depth < stack.count else { return }
            leaveFolderScan()
            storageLevels.pop(to: depth, lighting: StorageLevels.row(of: stack[depth], folder: storage.scanRoot))
        case .folder(let path):
            guard let current = storage.path ?? storage.lastRequestedPath, current != path else { return }
            let child = StorageState.contains(path, current)
                ? path + "/" + (current.dropFirst(path == "/" ? 1 : path.count + 1).split(separator: "/").first.map(String.init) ?? "")
                : nil
            storage.reopen(path)
            storageLevels.light(child)
        }
    }

    /// A group-row scan belongs to that group, including when Applications opens through Search.
    func cancelPendingStorageFolder() {
        guard storagePendingFolder != nil else { return }
        leaveFolderScan()
    }

    private func leaveFolderScan() {
        storagePendingFolder = nil
        if storage.isScanning { storage.cancel() }
    }
}
