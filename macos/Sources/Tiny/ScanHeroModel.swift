
import Foundation

/// A browser core's discovery lists before any scan (`FfiDiscoveredBrowser`), as the hub needs it: its name as the scan's progress
/// says it, and the bundle id LaunchServices is asked for.
struct BrowserFound: Equatable {
    let name: String
    let bundleID: String
}

