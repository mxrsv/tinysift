import Foundation
import TinyEngine

/// What Applications' Leftovers tab says about the `app-orphans` category (AP1,
/// SC3). Pure data built from `CleanState`'s reading and the category itself: no view, no Finder, no way to select or clean.
/// The category is report only, so a row is a folder to look at in Finder and nothing else.

enum LeftoversCopy {
    static let scanningTitle = "Scanning for leftovers…"
    static let failedTitle = "The scan couldn’t finish"

    static func folders(_ count: Int) -> String { "\(count) \(count == 1 ? "folder" : "folders")" }
}
