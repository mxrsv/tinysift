
import SwiftUI

/// The three families' symbol and one line on this page (the mock's `What Smart Clean checks` and `Currently checking`).
extension CleanCatalog.Screen {
    var railSymbol: String {
        switch self {
        case .cachesLogs: "shippingbox"
        case .developer: "hammer"
        case .filesTrash: "trash"
        }
    }

    var railLine: String {
        switch self {
        case .cachesLogs: "App, browser and chat caches, logs"
        case .developer: "Packages, build files, Xcode"
        case .filesTrash: "Old downloads, screenshots, Trash"
        }
    }
}

