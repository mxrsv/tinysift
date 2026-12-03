import AppKit
import Foundation

// A browser's whole memory and CPU in the Browsers page's detail head (B3, R9;
// task 09). Mock `usage`: memory with a
// small bar of the Mac's RAM, then CPU. The figures are the app's own per-app group (`AppGroups`: the app and its helpers, the
// grouping Applications, CPU and Memory read), never a sum made here; CPU is a share of the whole Mac, as the CPU table reads it. Only
// while the browser runs: a browser with no group in the last sample shows nothing. Never a figure per tab (B3).
//
// Public API
//   BrowserUsage.of(paths:groups:totalMemory:cores:)   the browser's figures from the last sample, nil when it is not running
//   BrowserUsage.installedPaths(_:)                     where macOS has the browser's bundle id installed

struct BrowserUsage: Equatable {
    /// "1.8 GB", "1.8 GB+" when a helper was not measured.
    let memory: String?
    /// The memory's share of the Mac's RAM, for the bar; nil without a total.
    let memoryShare: Double?
    /// "6%" of the whole Mac.
    let cpu: String?

    /// The group of the app at one of `paths` in the last sample. Nil when none runs, or when nothing of it was measured.
    static func of(paths: Set<String>, groups: [AppGroup], totalMemory: UInt64?, cores: Int?,
                   locale: Locale = .autoupdatingCurrent) -> BrowserUsage? {
        guard !paths.isEmpty, let group = groups.first(where: { $0.bundlePath.map(paths.contains) ?? false }) else { return nil }
        let memory = group.memoryBytes.map { CleanSizeMark.floor(group.memoryIsPartial).write(ResourceFormat.bytes(Double($0))) }
        let share = group.memoryBytes.flatMap { bytes in totalMemory.flatMap { $0 > 0 ? min(1, Double(bytes) / Double($0)) : nil } }
        let cpu = LookTableRows.macShare(group.cpuPercent, cores: cores ?? 0)
            .map { CleanSizeMark.floor(group.cpuIsPartial).write(ResourceFormat.percent($0, digits: 0, locale: locale)) }
        guard memory != nil || cpu != nil else { return nil }
        return BrowserUsage(memory: memory, memoryShare: share, cpu: cpu)
    }

    /// Every copy of the app macOS knows by `bundleID`, as the bundle paths `AppGroups` names its groups by.
    static func installedPaths(_ bundleID: String) -> Set<String> {
        Set(NSWorkspace.shared.urlsForApplications(withBundleIdentifier: bundleID).map { $0.standardizedFileURL.path })
    }
}
