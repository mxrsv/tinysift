import Foundation
import TinyEngine

/// The words and numbers on Clean's waiting stage ("By state").
/// The place count is the core's own list of visible categories; while it is unknown no copy carries a number.
enum CleanStageCopy {
    static let idleTitle = "Scan this Mac"
    static let scanningTitle = "Scanning this Mac"
    static let scanningText = "Sizes arrive when every place is checked."
    static let scanningCaption = "Read-only. Stopping changes nothing."
    static let nothingTitle = "Nothing worth moving"
    static let cancelledTitle = "Scan stopped"
    static let cancelledText = "Nothing was changed."
    static let failedTitle = "The scan couldn’t finish"

    static func idleText(places: Int?) -> String {
        let lead = places.map { "\($0) places" } ?? "Places"
        return "\(lead) where caches, logs and leftovers pile up. Read-only: nothing moves until you confirm."
    }

    static func nothingText(places: Int?) -> String {
        let lead = places.map { "All \($0) places came back empty." } ?? "Every place came back empty."
        return "\(lead) Caches grow back as you build and browse."
    }

    /// The percent in the sphere's centre; nil until core has said how many places it checks.
    static func percent(_ progress: FfiProgress?) -> Int? { progress?.fraction.map { Int($0 * 100) } }

    /// "21 of 29", or nil without a total.
    static func count(_ progress: FfiProgress?) -> String? {
        progress.flatMap { update in update.total.map { "\(update.completed) of \($0)" } }
    }

    /// The startup disk at warning (85% used) or critical (95%), with the word that goes with its symbol; nil below that
    /// and without a usable reading. The percent rounds down, so it never claims more than the disk holds.
    static func diskPill(_ disk: FfiDiskCapacity?) -> (severity: Severity, text: String)? {
        guard let disk, let used = StorageState.usedBytes(disk) else { return nil }
        let severity = Severity.disk(usedBytes: used, totalBytes: disk.totalBytes)
        let percent = Int(Double(used) / Double(disk.totalBytes) * 100)
        let name = StorageState.diskTitle(disk)
        switch severity {
        case .normal: return nil
        case .warning: return (severity, "\(name) is \(percent)% full")
        case .critical: return (severity, "\(name) is almost full (\(percent)%)")
        }
    }
}
