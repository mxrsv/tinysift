#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The Storage breakdown in the window, over a fixed breakdown shaped like the owner's Mac on 2026-11-24 (494.4 GB, 424.9 GB used,
/// 101.2 GB not measured without Full Disk Access). Nothing reads the disk. Each scene is a render, not the running app.
///
/// `storage-disk-never`: no result and none saved, the first-run intro (A17). `storage-disk-saved`: a relaunch over a measurement saved two
/// days ago (A16), read back through `DiskBreakdownStore`. `storage-disk-measuring`: a walk held at 1.3M of 9.5M files.
/// `storage-disk`: done without Full Disk Access, `Not measured` picked. `storage-disk-system`: measured with access, System Data picked,
/// containers folded into their apps. `storage-disk-failed`: a failure with no result. `storage-disk-worst`: a 4,000 GB disk with long names.
extension Main {
    static let diskBreakdownScenes: Set<SnapshotScene> = [.storageDiskNever, .storageDiskSaved, .storageDiskMeasuring, .storageDisk, .storageDiskSystem,
                                                          .storageDiskFailed, .storageDiskWorst, .storageDiskBack, .storageLevelApplications,
                                                          .storageLevelGroup, .storageLevelGap, .storageLevelFolder]

    @MainActor static func renderDiskBreakdown(_ scene: SnapshotScene, minimum: Bool = false, markers: URL, to url: URL) async throws {
        let worst = scene == .storageDiskWorst
        let report = worst ? DisplayDiskEngine.worst : DisplayDiskEngine.report(access: scene == .storageDiskSystem)
        // In the restored scene the live sample differs from the saved report.
        let liveFree = scene == .storageDiskSaved ? report.availableBytes / 2 : report.availableBytes
        var engine = DisplayDiskEngine(capacity: FfiDiskCapacity(name: "Macintosh HD - Data", mountPoint: "/System/Volumes/Data",
                                                                 totalBytes: report.containerBytes, availableBytes: liveFree))
        engine.report = report
        engine.holds = scene == .storageDiskMeasuring
        engine.error = scene == .storageDiskFailed ? .Io(detail: "failed to read /System/Volumes/Data: Input/output error (os error 5)") : nil
        let state = AppState(storageEngine: engine, uninstallEngine: DisplayUninstallEngine(listing: .apps), markerDirectory: markers,
                             cleanDefaults: cleanDefaults)
        state.screen = .storage
        state.sidebarWidth = AppState.clampSidebar(ProcessInfo.processInfo.environment["TINY_SNAPSHOT_SIDEBAR_WIDTH"].flatMap(Double.init) ?? 200)
        await state.storage.refreshCapacity().value
        var held: Task<Void, Never>?
        switch scene {
        case .storageDiskNever: break
        case .storageDiskSaved:
            // The app's launch path: a file written by an earlier run, loaded before the page draws. It lives in a folder of its own.
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("storage-disk-saved-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            let store = DiskBreakdownStore(file: folder.appendingPathComponent(DiskBreakdownStore.fileName))
            store.save(DiskBreakdownState.Result(report: report, at: Date().addingTimeInterval(-2 * 86_400 - 3_600)))
            state.breakdown.keep(in: store)
        case .storageDiskMeasuring:
            held = state.breakdown.measure()
            try await Task.sleep(for: .milliseconds(300))
        default:
            await state.breakdown.measure()?.value
        }
        if scene == .storageDiskSystem { state.breakdown.showsDisk = true }
        try await openLevel(scene, in: state)
        let size = minimum ? NSSize(width: WindowLayout.minimumWidth, height: WindowLayout.minimumHeight) : NSSize(width: 1180, height: 760)
        try await renderInTitledWindow(ProcessesView(state: state, startsPolling: false), size: size, to: url)
        state.breakdown.cancel()
        await held?.value
        print("Rendered \(scene.rawValue) on the fixture breakdown to \(url.path)")
    }
}

extension Main {
    /// The level a `storage-level-*` scene shows, opened through the same actions as a click.
    @MainActor static func openLevel(_ scene: SnapshotScene, in state: AppState) async throws {
        switch scene {
        case .storageDiskBack:
            // Back from Applications: the row is lit for about a second; the render is taken inside it.
            state.openStorageLevel(.applications)
            state.storageBack()
        case .storageLevelApplications:
            state.screen = .apps
            await state.uninstall.list()?.value
        case .storageLevelGroup:
            state.openStorageLevel(.group(.developer))
        case .storageLevelGap:
            state.openStorageLevel(.notMeasured)
        case .storageLevelFolder:
            state.openStorageLevel(.group(.documents))
            state.openStorageFolder(NSHomeDirectory() + "/Downloads")
            while state.storage.isScanning { try await Task.sleep(for: .milliseconds(50)) }
            state.storageFolderSettled()
        default:
            break
        }
    }
}

/// Display-only disk answers: the Storage scenes' folder tree for a folder scan, and a fixed breakdown for the disk.
struct DisplayDiskEngine: StorageEngine {
    var folders: DisplayStorageEngine
    var report: FfiDiskBreakdown?
    var holds = false
    var error: FfiError?

    init(capacity: FfiDiskCapacity) { folders = DisplayStorageEngine(capacity: capacity) }

    func diskCapacity() async -> FfiDiskCapacity? { await folders.diskCapacity() }

    func storageScan(_ root: String, token: CancellationToken, progress: any ProgressListener) async throws -> FfiStorageReport {
        try await folders.storageScan(root, token: token, progress: progress)
    }

    func diskBreakdown(token: CancellationToken, progress: any ProgressListener) async throws -> FfiDiskBreakdown {
        progress.onProgress(progress: FfiProgress(operation: "disk-breakdown", completed: 1_300_000, total: 9_500_000, message: "Measuring the disk",
                                                  foundBytes: nil, category: nil, currentCategory: nil))
        try await Task.sleep(for: .milliseconds(150))
        if let error { throw error }
        if holds {
            while !token.isCancelled() { try await Task.sleep(for: .milliseconds(50)) }
            throw FfiError.Cancelled
        }
        guard let report else { throw FfiError.Operation(detail: "no fixture") }
        return report
    }

    private static let gigabyte = 1_000_000_000.0
    private static func item(_ name: String, _ gb: Double, _ kind: FfiDiskItemKind = .folder, path: String? = nil) -> FfiDiskItem {
        let home = NSHomeDirectory()
        let shown = name.hasPrefix("~/") ? home + name.dropFirst(1) : name
        return FfiDiskItem(name: name, path: kind == .volume ? nil : (path ?? shown), bytes: UInt64(gb * gigabyte), kind: kind)
    }

    private static func group(_ group: FfiDiskGroup, _ items: [FfiDiskItem], smaller: UInt64 = 0, smallerGB: Double = 0) -> FfiDiskGroupReport {
        let smallerBytes = UInt64(smallerGB * gigabyte)
        return FfiDiskGroupReport(group: group, bytes: items.reduce(smallerBytes) { $0 + $1.bytes }, items: items, smallerCount: smaller,
                                  smallerBytes: smallerBytes)
    }

    /// The owner's Mac, shortened. Without access the containers, Mail, Messages and the Trash fall in `Not measured`.
    static func report(access: Bool) -> FfiDiskBreakdown {
        let containers: [FfiDiskItem] = access ? [
            item("com.utmapp.UTM", 41.2, .container, path: "~/Library/Containers/com.utmapp.UTM"),
            item("6N38VWS5BX.ru.keepcoder.Telegram", 8.1, .container, path: "~/Library/Group Containers/6N38VWS5BX.ru.keepcoder.Telegram"),
            item("ru.keepcoder.Telegram", 4.5, .container, path: "~/Library/Containers/ru.keepcoder.Telegram"),
            item("com.anthropic.claudefordesktop", 4.1, .container, path: "~/Library/Containers/com.anthropic.claudefordesktop"),
            item("1C989124-A596-4874-98AE-E96369D06A7B", 2.3, .container, path: "~/Library/Containers/1C989124-A596-4874-98AE-E96369D06A7B"),
            item("com.google.Chrome", 1.8, .container, path: "~/Library/Containers/com.google.Chrome"),
        ] : []
        let documents = [item("~/Documents", 38.4), item("~/Downloads", 14.2), item("~/Movies", 8.1), item("~/Desktop", 4.3), item("~/Pictures", 2.9),
                         item("~/Music", 0.6)] + (access ? [item("~/Library/Mail", 3.0), item("~/.Trash", 2.8), item("~/Library/Messages", 0.5)] : [])
        let groups = [
            group(.applications, [item("Cursor", 1.6, .app, path: "/Applications/Cursor.app"), item("Google Chrome", 1.4, .app, path: "/Applications/Google Chrome.app"),
                                  item("Claude", 1.1, .app, path: "/Applications/Claude.app"), item("Notion", 0.7, .app, path: "/Applications/Notion.app"),
                                  item("Telegram", 0.4, .app, path: "/Applications/Telegram.app"), item("UTM", 0.3, .app, path: "/Applications/UTM.app")],
                  smaller: 84, smallerGB: 12.9),
            group(.documents, documents, smaller: 31, smallerGB: 2.6),
            group(.developer, [item("~/Library/Developer", 41.2), item("~/.rustup", 12.8), item("~/.cargo", 9.6), item("~/.ollama", 8.4),
                               item("~/.npm", 7.4), item("~/.cache", 6.1), item("~/.bun", 4.2), item("~/.gradle", 3.1)], smaller: 46, smallerGB: 3.5),
            group(.iCloudDrive, [item("iCloud Drive", 1.8, path: "~/Library/Mobile Documents/com~apple~CloudDocs"), item("Pages", 0.2, path: "~/Library/Mobile Documents/com~apple~Pages")],
                  smaller: 9, smallerGB: 0.1),
            group(.otherUsers, [item("/Users/Shared", 0.4)]),
            group(.macOs, [item("System volume", 13.8, .volume), item("Preboot", 11.2, .volume), item("Recovery and other volumes", 1.8, .volume)]),
            group(.systemData, containers + [item("~/Library/Application Support", 31.2), item("/private/var", 23.4), item("~/Library/Caches", 18.7),
                                             item("/Library", 14.9), item("Swap (VM volume)", 5.4, .volume), item("~/Library/Logs", 3.2), item("/opt", 2.9)],
                  smaller: 212, smallerGB: access ? 25.9 : 8.8),
        ]
        let used: UInt64 = 424_900_000_000
        let measured = groups.reduce(UInt64(0)) { $0 + $1.bytes }
        let refused = (access ? [] : [FfiDiskRefusedPaths(refusal: .privacy, count: 655, paths: ["~/Library/Containers", "~/Library/Group Containers",
                                                                                                  "~/Library/Mail", "~/Library/Messages", "~/.Trash"])])
            + [FfiDiskRefusedPaths(refusal: .otherAccount, count: 20, paths: ["/Users/dev", "/Users/Guest"]),
               FfiDiskRefusedPaths(refusal: .system, count: 258, paths: ["/.Spotlight-V100", "/Library/Application Support/com.apple.TCC"])]
        return FfiDiskBreakdown(containerBytes: 494_400_000_000, availableBytes: 494_400_000_000 - used, usedBytes: used,
                                measuredBytes: min(measured, used), notMeasuredBytes: used > measured ? used - measured : 0, inexact: measured > used,
                                entriesWalked: 6_800_000, groups: groups, refused: refused)
    }

    /// Worst case: a 4,000 GB disk almost full, names that run past every column, nothing left unmeasured.
    static var worst: FfiDiskBreakdown {
        let groups = [
            group(.applications, [item("An Application With A Name Long Enough To Need Every Pixel Of The Row", 212.4, .app, path: "/Applications/Long.app")],
                  smaller: 1_204, smallerGB: 801.7),
            group(.documents, [item("~/A folder named by someone who had a lot of time and a lot to say about its contents", 1_011.4),
                               item("~/Downloads", 412.0)], smaller: 12_847, smallerGB: 390.2),
            group(.developer, [item("~/Library/Developer", 288.1)]),
            group(.otherUsers, [item("/Users/Shared", 96.3)]),
            group(.macOs, [item("System volume", 14.2, .volume), item("Preboot", 11.9, .volume), item("Recovery and other volumes", 1.8, .volume)]),
            group(.systemData, [item("1C989124-A596-4874-98AE-E96369D06A7B", 402.6, .container, path: "~/Library/Containers/1C989124-A596-4874-98AE-E96369D06A7B"),
                                item("com.example.a-container-no-installed-app-claims.helper", 88.0, .container, path: "~/Library/Containers/com.example.helper"),
                                item("com.utmapp.UTM", 41.2, .container, path: "~/Library/Containers/com.utmapp.UTM")], smaller: 3_118, smallerGB: 216.7),
        ]
        let measured = groups.reduce(UInt64(0)) { $0 + $1.bytes }
        return FfiDiskBreakdown(containerBytes: 4_000_000_000_000, availableBytes: 4_000_000_000_000 - measured, usedBytes: measured, measuredBytes: measured,
                                notMeasuredBytes: 0, inexact: false, entriesWalked: 48_000_000, groups: groups, refused: [])
    }
}
#endif
