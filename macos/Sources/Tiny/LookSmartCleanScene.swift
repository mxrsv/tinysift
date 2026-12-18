#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The fixture Mac's disk and the Smart Clean ticks and running apps the board's Review and result scenes draw on.
enum LookSmartCleanScene {
    private static func process(_ pid: UInt32, _ name: String, executable: String) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: nil, isCurrentUser: true, parentPid: nil, startTime: 1, cpuPercent: 0, cpuMeasured: true,
                       memoryBytes: 1, executablePath: executable, refusal: nil)
    }

    /// The app groups of the sample behind a held line: an app by name with its main executable in its bundle, as the app's list of groups
    /// holds it; a command-line tool (`tools`) is a member of the terminal that started it, outside that terminal's bundle.
    @MainActor static func running(held: [String], tools: Set<String>) -> [AppGroup] {
        var groups: [AppGroup] = []
        for (at, name) in held.enumerated() {
            if tools.contains(name) {
                let terminal = "iTerm2"
                groups.append(AppGroup(id: terminal, name: terminal, bundlePath: "/Applications/\(terminal).app", members: [
                    process(UInt32(100 + at), terminal, executable: "/Applications/\(terminal).app/Contents/MacOS/\(terminal)"),
                    process(UInt32(200 + at), name, executable: "/Users/me/.cargo/bin/\(name)")]))
            } else {
                groups.append(AppGroup(id: name, name: name, bundlePath: "/Applications/\(name).app", members: [
                    process(UInt32(300 + at), name, executable: "/Applications/\(name).app/Contents/MacOS/\(name)")]))
            }
        }
        return groups
    }

    enum Ticked: Equatable {
        case largest(Int)
        case all
        /// Only this card (its id in the page's rows).
        case only(String)
    }

    /// The busy Mac's disk, the same one Overview and Storage draw (`DiskBreakdownSnapshot`: 494.4 GB, 424.9 GB used): 69.5 GB free before a
    /// run and 117.5 GB after it (more than half of what the run frees, so no holds line). One disk across scenes, so the marketing shots agree.
    static let capacity: Int64 = 494_400_000_000
    static let freeBefore: Int64 = 69_500_000_000
    static let freeAfter: Int64 = 117_500_000_000

    /// Clears every tick, then ticks the largest `n` rows (or all), each with its own tick box's click (FG4), as a person would.
    @MainActor static func tick(_ ticked: Ticked, in clean: CleanState) {
        let rows = SmartCleanRefreshResults.make(clean: clean).rows
        for row in rows where row.check != .off { clean.toggle(card: row.id) }
        if case .only(let id) = ticked {
            for row in rows where row.id == id { clean.toggle(card: row.id) }
            return
        }
        let count = if case .largest(let n) = ticked { n } else { rows.count }
        for row in rows.prefix(count) { clean.toggle(card: row.id) }
    }
}
#endif
