import Foundation

// How the app shows the figures of a scan from before this launch (spec 2026-12-13-widget-board, D353): gray, with a clock and the
// scan's age, and Scan Again beside them, so nobody takes them for a scan that just ran. Logic only; `BoardTile.swift` and
// `BoardLastScanBanner.swift` draw it.
//
// Public API
//   LastScanSwitch.isOn            on in a development or canary build, off for release
//   LastScanLook                   the words of a tile and of a sheet's banner

enum LastScanSwitch {
    /// Checks set it; nil follows the Develop menu.
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.lastScanLook) }
}

enum LastScanLook {
    static let scanAgain = "Scan Again"
    static let bannerText = "Scan again to see what’s there now."

    /// `Last scan 2 days ago`: a tile's caption.
    static func caption(_ age: String) -> String { "Last scan \(age)" }
    /// `Breakdown from 2 days ago`: over the large Disk's bar, whose figure is read now.
    static func breakdown(_ age: String) -> String { "Breakdown from \(age)" }
    /// `Results from 2 days ago`: a sheet's banner.
    static func bannerTitle(_ age: String) -> String { "Results from \(age)" }

    /// A sheet's header words without the scan's age, which the banner under them says: `Home folder · scanned 2 days ago` keeps its scope.
    static func scope(of header: String) -> String {
        guard let age = header.range(of: " · \(BoardTools.scanned) ", options: .backwards) else { return header }
        return String(header[..<age.lowerBound])
    }
}
