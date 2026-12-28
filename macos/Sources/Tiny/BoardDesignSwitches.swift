import Foundation

// The switches of the board's design round (spec 2026-12-13-widget-board, D297, D299 and D320). Logic only.
//
// Public API
//   ResultDiskSwitch    the Result sheet's large figure and its disk bar (D297)
//   ToolScanSwitch      one body for a tool sheet's first scan, with its figure and Stop (D320)
//   BoardMotionSwitch   hover, press, bars and level changes that move (D299)

/// Each is on in development and canary builds, where the Develop menu turns it off and on, and off in a release until the owner says it
/// is on. Checks set `override`.
enum ResultDiskSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.resultDisk) }
}

enum ToolScanSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.toolScan) }
}

enum BoardMotionSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.boardMotion) }
}
