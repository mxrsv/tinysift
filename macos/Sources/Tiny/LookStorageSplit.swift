import Darwin
import Foundation
import TinyEngine

/// Overview's Storage card in three parts (NL-F13, AC-O3; DS59, DS73, DS80): Apps, System
/// and Files beside Free. Used = total − available; Apps = what `/Applications` holds; System = the space the startup disk's APFS
/// system volumes use; Files = the rest of used. The three add up to used. A logic type: the checks read it.
struct LookStorage: Equatable {
    struct Part: Equatable, Identifiable {
        enum Kind: String { case apps = "Apps", system = "System", files = "Files", free = "Free" }

        let kind: Kind
        /// What the legend says: Apps as the Applications page totals `/Applications`, System as `diskutil` reads it (AC-O3).
        let bytes: UInt64
        /// The bar's length; `bytes` except when Apps and System read more than used, see `init`.
        let drawn: UInt64
        var id: Kind { kind }
        var name: String { kind.rawValue }
        var text: String { "\(LookOverviewModel.decimalGB(bytes)) \(ResourceFormat.gb)" }
    }

    let totalBytes: UInt64
    let usedBytes: UInt64
    /// Apps, System, Files and Free, in the legend's order, adding up to the disk; nil until both Apps and System have been read (the
    /// card then shows used and free only, never a guessed split).
    let parts: [Part]?

    var total: String { "\(LookOverviewModel.decimalGB(totalBytes)) \(ResourceFormat.gb)" }
    var used: String { "\(LookOverviewModel.decimalGB(usedBytes)) \(ResourceFormat.gb)" }
    var usedShare: Double { Double(usedBytes) / Double(totalBytes) }
    var percent: String { ResourceFormat.percent(usedShare * 100) }
    var free: String { "\(LookOverviewModel.decimalGB(totalBytes - usedBytes)) \(ResourceFormat.gb)" }

    /// `apps` and `system` in bytes, nil while unread. APFS counts purgeable space as available, so the two can read more than used
    /// (total − available): the legend still says each as read, so Apps equals the Applications page (AC-O3), and the bar draws them
    /// shrunk together into used, with Files at what is left (zero then). Otherwise the three parts add up to used, bar and legend alike.
    init?(_ capacity: FfiDiskCapacity, apps: UInt64?, system: UInt64?) {
        guard capacity.totalBytes > 0 else { return nil }
        totalBytes = capacity.totalBytes
        usedBytes = capacity.totalBytes - min(capacity.availableBytes, capacity.totalBytes)
        guard let apps, let system else {
            parts = nil
            return
        }
        let known = Double(apps) + Double(system)
        let scale = known > Double(usedBytes) && known > 0 ? Double(usedBytes) / known : 1
        let appsDrawn = min(UInt64((Double(apps) * scale).rounded(.down)), usedBytes)
        // Shrunk, the two fill used exactly: what rounding leaves is System's, never a sliver of Files.
        let systemDrawn = scale < 1 ? usedBytes - appsDrawn : min(system, usedBytes - appsDrawn)
        let files = usedBytes - appsDrawn - systemDrawn
        let free = totalBytes - usedBytes
        parts = [Part(kind: .apps, bytes: apps, drawn: appsDrawn), Part(kind: .system, bytes: system, drawn: systemDrawn),
                 Part(kind: .files, bytes: files, drawn: files), Part(kind: .free, bytes: free, drawn: free)]
    }

    /// Apps: the Applications page's list, the apps in `/Applications` and its folders (the engine lists that folder only).
    static func appsBytes(_ apps: [FfiInstalledApp]) -> UInt64? {
        let inside = apps.filter { $0.path.hasPrefix(applicationsFolder + "/") }
        guard !inside.isEmpty else { return nil }
        return inside.reduce(UInt64(0)) { $0.addingReportingOverflow($1.sizeBytes).overflow ? .max : $0 + $1.sizeBytes }
    }

    static let applicationsFolder = "/Applications"
}

/// The space the startup disk's APFS system volumes use (DS80): every volume with a system role in the container that holds the Data
/// volume, read from `diskutil apfs list -plist`, which needs no permission. A logic type for the parsing; the read runs off the main
/// actor.
enum LookSystemVolumes {
    /// The roles macOS gives its own volumes. The Data volume and a volume the user made (no role) are Files.
    static let systemRoles: Set<String> = ["System", "Preboot", "Recovery", "Update", "VM", "xART", "Hardware", "Baseband"]

    /// Bytes used by the system volumes of the container whose volumes include `dataDevice` (`disk3s5`); nil when the plist does not
    /// hold that container.
    static func systemBytes(plist: Data, dataDevice: String) -> UInt64? {
        guard let root = try? PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any],
              let containers = root["Containers"] as? [[String: Any]] else { return nil }
        for container in containers {
            let volumes = container["Volumes"] as? [[String: Any]] ?? []
            guard volumes.contains(where: { $0["DeviceIdentifier"] as? String == dataDevice }) else { continue }
            return volumes.reduce(UInt64(0)) { sum, volume in
                let roles = Set(volume["Roles"] as? [String] ?? [])
                guard !roles.isDisjoint(with: systemRoles), let used = (volume["CapacityInUse"] as? NSNumber)?.uint64Value else { return sum }
                return sum + used
            }
        }
        return nil
    }

    static let dataMount = "/System/Volumes/Data"
    static let diskutil = "/usr/sbin/diskutil"

    /// The device the Data volume is mounted from (`disk3s5`), or nil.
    static func dataDevice(mount: String = dataMount) -> String? {
        var info = statfs()
        guard statfs(mount, &info) == 0 else { return nil }
        let from = withUnsafePointer(to: &info.f_mntfromname) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
        }
        return from.hasPrefix("/dev/") ? String(from.dropFirst("/dev/".count)) : nil
    }

    /// `diskutil`'s arguments for the APFS list.
    static let listArguments = ["apfs", "list", "-plist"]
    /// A healthy `diskutil apfs list` answers in well under a second; one that has not after this is stopped.
    static let timeout: TimeInterval = 5

    /// Runs `diskutil` off the main actor and parses its answer: nil when it fails or does not answer within `timeout` (it is then
    /// stopped), never zero. `device` and `run` are the checks' seams.
    static func read(timeout: TimeInterval = timeout, device: @escaping @Sendable () -> String? = { dataDevice() },
                     run: @escaping @Sendable () -> any LookToolRun = { LookProcessRun(executable: diskutil, arguments: listArguments) }) async -> UInt64? {
        await Task.detached(priority: .utility) { () -> UInt64? in
            guard let device = device(), let data = await LookToolRunner.output(of: run(), timeout: timeout) else { return nil }
            return systemBytes(plist: data, dataDevice: device)
        }.value
    }
}

/// What Overview's Storage card needs beyond the disk's capacity, kept for the app's run so nothing is read on every tick: the system
/// volumes' size (read at most every `interval`, off the main actor) and the last Apps total, kept across launches so the card is
/// split before the Applications list has been read again.
@MainActor @Observable final class LookStorageSplitState {
    private(set) var systemBytes: UInt64?
    /// The Apps total the Applications list last gave, from this run or an earlier one.
    private(set) var savedAppsBytes: UInt64?
    @ObservationIgnored private var readAt: Date?
    @ObservationIgnored private var reading = false
    @ObservationIgnored private let readSystem: @Sendable () async -> UInt64?
    @ObservationIgnored private let defaults: UserDefaults

    /// The system volumes change with an OS update, not by the minute.
    static let interval: TimeInterval = 600
    static let appsKey = "look.storage.appsBytes"

    init(defaults: UserDefaults, readSystem: @escaping @Sendable () async -> UInt64? = { await LookSystemVolumes.read() }) {
        self.defaults = defaults
        self.readSystem = readSystem
        savedAppsBytes = (defaults.object(forKey: Self.appsKey) as? NSNumber)?.uint64Value
    }

    /// Reads the system volumes when they were never read or `interval` has passed; one read at a time.
    @discardableResult
    func refreshIfNeeded(now: Date = Date()) -> Task<Void, Never>? {
        guard !reading, readAt.map({ now.timeIntervalSince($0) >= Self.interval }) ?? true else { return nil }
        reading = true
        let read = readSystem
        return Task {
            let bytes = await read()
            reading = false
            use(system: bytes, at: now)
        }
    }

    /// A read's answer: a failed read keeps the last good figure and is tried again after `interval`.
    func use(system bytes: UInt64?, at date: Date) {
        if let bytes { systemBytes = bytes }
        readAt = date
    }

    /// Keeps the Apps total the Applications list gave, for the next launch.
    func remember(apps bytes: UInt64?) {
        guard let bytes, bytes != savedAppsBytes else { return }
        savedAppsBytes = bytes
        defaults.set(NSNumber(value: bytes), forKey: Self.appsKey)
    }
}

/// When Overview asks the Applications list again for its Apps figure (NL-F13, AC-O3). The list answers Waiting while a write holds
/// core's gate (`FfiError.Busy`); Overview then asks once more, never in a loop: a moment after the write the app knows of ends, or, when
/// the app knows of none, once after `settle`. A second Waiting with nothing changed waits for the next change of this value.
struct LookAppsRetry: Equatable {
    /// The list answered Waiting.
    let waiting: Bool
    /// A write the app knows of holds core's gate (`AppState.runningWrite(besides: .appList)`).
    let held: Bool

    /// Whether to ask again, after `settle`: not while a known write still holds the gate (its end changes `held`).
    var asksAgain: Bool { waiting && !held }

    /// A moment for the gate a write just let go of; also the one wait when no holder is known.
    static let settle = Duration.seconds(1)
}

extension AppState {
    /// What decides Overview's retry of the Applications list; the page re-runs `retryAppsListForOverview` when it changes.
    var overviewAppsRetry: LookAppsRetry {
        LookAppsRetry(waiting: uninstall.isWaitingToList, held: runningWrite(besides: .appList) != nil)
    }

    /// Asks the Applications list again once, when `overviewAppsRetry` says so: the list itself runs off the main actor (the engine
    /// actor), so nothing is walked here. A run that installs, updates or uninstalls an app lists again when it finishes
    /// (`UninstallState.close`, `cask.onRunFinished`, the Applications page's Done), and Overview reads that same list.
    func retryAppsListForOverview(after wait: Duration = LookAppsRetry.settle) async {
        guard overviewAppsRetry.asksAgain, (try? await Task.sleep(for: wait)) != nil, overviewAppsRetry.asksAgain else { return }
        await uninstall.listIfNeeded()?.value
    }
}
