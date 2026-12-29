import Foundation
import TinyEngine

// What the wider Large Files scan adds to the page (spec 2026-12-25-large-files-wider-scan). Logic only, no SwiftUI.
//
// Public API
//   LargeFilesAge           the age filter's choices; `Any age` until the person picks another
//   LargeFilesLeftOut       the panel that names each place the scan leaves out, and why

/// How long ago a file last changed, at least.
enum LargeFilesAge: String, CaseIterable, Sendable {
    case any
    case month
    case quarter
    case year

    var days: Int64? {
        switch self {
        case .any: nil
        case .month: 30
        case .quarter: 90
        case .year: 365
        }
    }

    var label: String {
        switch self {
        case .any: "Any age"
        case .month: "30 days or older"
        case .quarter: "90 days or older"
        case .year: "1 year or older"
        }
    }

    /// The newest change, in seconds since 1970, a file may have and still be shown; nil shows every file.
    func newestShown(at now: Date) -> Int64? { days.map { Int64(now.timeIntervalSince1970) - $0 * 86_400 } }
}

/// `See what and why`: the places no scan of this page looks in. Each line is a rule of core's walk (docs/internals/clean.md, "Large Files").
struct LargeFilesLeftOut: Equatable {
    struct Place: Equatable, Identifiable {
        let name: String
        let why: String
        var id: String { name }
    }

    static let line = "Some places are left out."
    static let link = "See what and why"
    static let title = "Left out of this list"
    static let lead = "Moving these here could break an app or a project."
    static let elsewhere = "Looking for something else?"

    let places: [Place]

    /// `unchecked` are the projects git could not answer for in this scan; `libraries` says it ran without Full Disk Access, so the libraries
    /// macOS would ask about were left alone (`LargeFilesState.readsMediaLibraries`).
    init(unchecked: [String], libraries: Bool = false) {
        var places = [
            Place(name: "App data", why: "The Library folder. Remove it in the app, or with Smart Clean when it is a cache."),
            Place(name: "Hidden folders", why: "Data your tools keep. AI models in them are still listed."),
            Place(name: "Build folders", why: "Only when a file shows a tool made them. Projects lists most of these."),
            Place(name: "Files git tracks", why: "They are part of a project. Removing one changes the project."),
            Place(name: "Files only in iCloud", why: "They take no space on this Mac. A document kept partly in iCloud is left out too."),
        ]
        if libraries {
            places.append(Place(name: "Photos, Music and TV libraries", why: "TinySift measures them only with Full Disk Access. Media kept outside a library is listed like any other file."))
        }
        if !unchecked.isEmpty {
            places.append(Place(name: "Projects git could not check", why: Self.unchecked(unchecked)))
        }
        self.places = places
    }

    static let namesShown = 3

    /// The projects git could not answer for, by name, and what that means for their files.
    static func unchecked(_ projects: [String]) -> String {
        let names = projects.map { ($0 as NSString).lastPathComponent }
        let shown = names.prefix(namesShown).joined(separator: ", ")
        let more = names.count - min(names.count, namesShown)
        return "\(shown)\(more > 0 ? " and \(more) more" : ""). TinySift cannot tell which of their files git has."
    }
}
