import Foundation
import IOKit

/// The Mac's core layout, read once from the device tree: it cannot change while the app runs. On an M4 Pro, load kept to the
/// efficiency cores (`taskpolicy -b`) moved exactly the indices this calls Efficiency, the first four.
enum CoreClusters {
    /// By logical CPU number; `nil` where the tree does not say (Intel).
    static let kinds: [CoreKind]? = read()

    private static func read() -> [CoreKind]? {
        let cpus = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/cpus")
        guard cpus != 0 else { return nil }
        defer { IOObjectRelease(cpus) }
        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(cpus, kIODeviceTreePlane, &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var byNumber: [Int: CoreKind] = [:]
        while case let cpu = IOIteratorNext(iterator), cpu != 0 {
            defer { IOObjectRelease(cpu) }
            guard let number = property(cpu, "logical-cpu-id") as? Int, let type = (property(cpu, "cluster-type") as? Data)?.first else { return nil }
            byNumber[number] = type == UInt8(ascii: "E") ? .efficiency : .performance
        }
        let kinds = (0..<byNumber.count).compactMap { byNumber[$0] }
        return kinds.count == byNumber.count && !kinds.isEmpty ? kinds : nil
    }

    private static func property(_ entry: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }
}
