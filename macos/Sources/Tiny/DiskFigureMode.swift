import SwiftUI

/// Which figure the Disk cards lead with: what is used, or what is still available. One choice for the whole app: Overview's Disk
/// tile and the menu bar popover's Disk card read the same stored key, so a toggle on one changes the other.
enum DiskFigureMode: String {
    case used, available

    static let key = "diskFigureMode"

    var toggled: DiskFigureMode { self == .used ? .available : .used }

    /// The icon says what a press switches to, and the label names it for VoiceOver and the tooltip.
    var toggleLabel: String { self == .used ? "Show available space" : "Show used space" }

    /// The unit word after the figure: `used` or `available`.
    var word: String { rawValue }
}

/// The small swap icon on a Disk card's head. It flips `DiskFigureMode` for every Disk surface.
struct DiskFigureToggle: View {
    @AppStorage(DiskFigureMode.key) private var raw = DiskFigureMode.used.rawValue

    var body: some View {
        let mode = DiskFigureMode(rawValue: raw) ?? .used
        LookIconButton(symbol: "arrow.left.arrow.right", label: mode.toggleLabel, height: Theme.LookSize.smallControl, tint: Theme.Look.ink3) {
            raw = mode.toggled.rawValue
        }
    }
}
