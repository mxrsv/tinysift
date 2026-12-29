import Foundation
import TinyEngine

// Settings › Clean › Search for projects in (Settings spec S8): folders of the home where scans look for projects beside the ones they look in
// anyway. Logic only. Core judges every folder, here when it is added and again on every scan (`providers/project_roots.rs`).
//
// Public API
//   ProjectFolders.refusal(_:)      why core would not search a folder being added; nil when it would
//   ProjectFolders.note(_:)         what a listed folder's row says; nil while it is searched

enum ProjectFolders {
    static let title = "Search for projects in"
    static let intro = "Scans look here for projects and their build output, beside the folders they look in already. Adding a folder selects and cleans nothing."
    static let none = "No folders added."

    /// Why a result found in a folder removed since cannot be cleaned.
    static let changed = "The folders searched for projects changed. Nothing was changed; scan again."

    static func refusal(_ found: FfiProjectFolder) -> String? {
        switch found {
        case .searched: nil
        case .alreadySearched: "Scans already look in that folder."
        case .missing: "That folder can’t be read."
        case .outsideHome: "Choose a folder inside your home folder, on the same disk."
        case .linked: "That folder is a link. Choose the folder it leads to."
        case .installed: "That folder holds what macOS, apps or tools keep, not projects."
        case .cloud: "That folder belongs to a cloud app. Scans never look for projects there."
        }
    }

    static func note(_ found: FfiProjectFolder) -> String? {
        switch found {
        case .searched: nil
        case .alreadySearched: "Scans look here already."
        case .missing: "This folder isn’t there, or can’t be read now. Scans look in it again once they can."
        case .outsideHome, .linked, .installed, .cloud: "Not searched. " + (refusal(found) ?? "")
        }
    }
}
