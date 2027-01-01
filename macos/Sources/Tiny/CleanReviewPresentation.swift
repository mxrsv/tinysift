import Foundation
import Observation
import TinyEngine

/// Independent measurement limits. Together they establish neither an upper nor a lower bound.
struct CleanSizeUncertainty: Equatable {
    var unreadable = false
    /// The source marks an upper estimate; this flag does not identify its cause.
    var upperBound = false

    init(unreadable: Bool = false, upperBound: Bool = false) {
        self.unreadable = unreadable
        self.upperBound = upperBound
    }

    init(_ candidates: [FfiCleanCandidate]) {
        unreadable = candidates.contains { $0.unreadableEntries > 0 }
        upperBound = candidates.contains(where: \.sizeIsUpperBound)
    }

    func union(_ other: Self) -> Self {
        Self(unreadable: unreadable || other.unreadable, upperBound: upperBound || other.upperBound)
    }
}

/// How much of an item's size the scan measured; an unreadable zero has no measured size.
enum ReviewSize: Equatable {
    case measured(UInt64)
    case upTo(UInt64)
    case atLeast(UInt64)
    case incompleteEstimate(UInt64)
    case unavailable

    init(_ candidate: FfiCleanCandidate) {
        if candidate.unreadableEntries > 0 && candidate.sizeIsUpperBound { self = .incompleteEstimate(candidate.sizeBytes) }
        else if candidate.unreadableEntries == 0 { self = candidate.sizeIsUpperBound ? .upTo(candidate.sizeBytes) : .measured(candidate.sizeBytes) }
        else if candidate.sizeBytes > 0 { self = .atLeast(candidate.sizeBytes) }
        else { self = .unavailable }
    }

    var bucket: ReviewBucket {
        switch self {
        case .measured, .upTo: return .measured
        case .atLeast, .incompleteEstimate: return .partial
        case .unavailable: return .unavailable
        }
    }

    var bytes: UInt64 {
        switch self {
        case .measured(let value), .upTo(let value), .atLeast(let value), .incompleteEstimate(let value): return value
        case .unavailable: return 0
        }
    }
}

/// Rows of one category are listed bucket by bucket, so a partial or unknown size never sits among exact ones.
enum ReviewBucket: Int, CaseIterable { case measured, partial, unavailable }

struct ReviewRow: Identifiable, Equatable {
    let candidate: FfiCleanCandidate
    let size: ReviewSize
    /// Last path component, with parent components added until it differs from every other reviewed path.
    let name: String
    /// Parent folder, `~` for the home folder.
    let parentPath: String
    /// Another reviewed candidate has this very path, so only its ID tells them apart.
    let sharesPath: Bool
    var id: String { candidate.id }
}

struct ReviewBlock: Identifiable, Equatable {
    let bucket: ReviewBucket
    let rows: [ReviewRow]
    var id: ReviewBucket { bucket }
}

struct ReviewSection: Identifiable, Equatable {
    let category: FfiCleanCategory
    let blocks: [ReviewBlock]
    var id: String { category.id }
}

/// Pure projection of the review list: category order is kept, rows are ordered inside each category.
/// It reads candidates only, so sorting or expanding can never change a selection.
enum CleanReviewPresentation {
    /// Pending and held categories, plus those already opened for inspection. Retention is presentation only:
    /// it never selects an item, and lets an unchecked category stay reachable for this review session.
    static func reviewed(_ categories: [FfiCleanCategory], selection: Set<String>, covered: Set<String>,
                         held: Set<String> = [], retained: Set<String> = []) -> [FfiCleanCategory] {
        categories.filter { category in
            retained.contains(category.id)
                || category.candidates.contains { selection.contains($0.id) || covered.contains($0.id) || held.contains($0.id) }
        }
    }

    static func sections(_ categories: [FfiCleanCategory], home: String = NSHomeDirectory()) -> [ReviewSection] {
        let paths = categories.flatMap(\.candidates).map(\.path)
        let names = displayNames(paths)
        let counts = paths.reduce(into: [String: Int]()) { $0[components($1).joined(separator: "/"), default: 0] += 1 }
        let simulators = CleanCopy.simulatorNames(categories.flatMap(\.candidates))
        return categories.map { category in
            let rows = category.candidates.map { candidate in
                // A runtime's path is a placeholder that names nothing on disk: it shows its name and kind instead.
                let runtime = CleanCopy.runtimeName(candidate)
                // A model shows its own name, not the store's folder name (AM3).
                let model = CleanModelNames.name(categoryID: category.id, path: candidate.path, tags: CleanModelNames.tags(candidate))
                // A transcript shows the project its session ran in, not the session file's ID (core 05b841f, `AgentProject`).
                let project = agentProject(candidate)
                let leftover = ToolLeftovers.name(categoryID: category.id, path: candidate.path)
                return ReviewRow(candidate: candidate, size: ReviewSize(candidate),
                                 name: runtime ?? model ?? project ?? leftover ?? FoundMore.packages(candidate) ?? simulators[candidate.id]
                                     ?? names[candidate.path] ?? candidate.path,
                                 parentPath: runtime == nil ? parent(of: candidate.path, home: home) : CleanCopy.placeholderKind(path: candidate.path),
                                 sharesPath: (counts[components(candidate.path).joined(separator: "/")] ?? 0) > 1)
            }
            let blocks = ReviewBucket.allCases.compactMap { bucket -> ReviewBlock? in
                let inBucket = rows.filter { $0.size.bucket == bucket }.sorted(by: precedes)
                return inBucket.isEmpty ? nil : ReviewBlock(bucket: bucket, rows: inBucket)
            }
            return ReviewSection(category: category, blocks: blocks)
        }
    }

    /// Larger first, then path, then ID: the same order on every render and every scan.
    private static func precedes(_ a: ReviewRow, _ b: ReviewRow) -> Bool {
        if a.size.bytes != b.size.bytes { return a.size.bytes > b.size.bytes }
        if a.candidate.path != b.candidate.path { return a.candidate.path < b.candidate.path }
        return a.candidate.id < b.candidate.id
    }

    // MARK: Names and paths

    static func components(_ path: String) -> [String] { path.split(separator: "/").map(String.init) }

    /// The project folder an agent transcript's session ran in, by its last component; nil when core could not tell.
    static func agentProject(_ candidate: FfiCleanCandidate) -> String? {
        for case .agentProject(let name) in candidate.evidence where !name.isEmpty { return name }
        return nil
    }

    /// "session 0b4e1f2c": the session file's ID, short as git writes a commit, beside the project that names the row.
    static func sessionLabel(path: String) -> String {
        let stem = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        return "session " + String(stem.prefix(8))
    }

    /// Path → shortest trailing name that differs from every other reviewed path; equal paths share one name.
    static func displayNames(_ paths: [String]) -> [String: String] {
        let spellings = Dictionary(grouping: Set(paths)) { components($0) }
        let byLast = Dictionary(grouping: Array(spellings.keys)) { $0.last ?? "/" }
        let label = { (parts: [String], depth: Int) in parts.isEmpty ? "/" : parts.suffix(depth).joined(separator: "/") }
        var names: [String: String] = [:]
        for group in byLast.values {
            var depth = 1
            let deepest = group.map(\.count).max() ?? 1
            while depth < deepest, Set(group.map { label($0, depth) }).count < group.count { depth += 1 }
            for parts in group {
                for spelling in spellings[parts] ?? [] { names[spelling] = label(parts, max(depth, telling(parts))) }
            }
        }
        return names
    }

    /// The fewest trailing components that still say what the item is: `app/target/debug` for a Rust target's child (CE-A2), not
    /// `debug`; `2026/10/30` for a Codex day folder (CE-A5), not `30`. A longer suffix of a unique name stays unique.
    static func telling(_ parts: [String]) -> Int {
        if parts.count >= 3, parts[parts.count - 2] == "target" { return 3 }
        let dated = parts.reversed().prefix { !$0.isEmpty && $0.allSatisfy(\.isNumber) }.count
        return dated >= 2 ? dated : 1
    }

    static func parent(of path: String, home: String = NSHomeDirectory()) -> String {
        abbreviate("/" + components(path).dropLast().joined(separator: "/"), home: home)
    }

    /// `~` for the home folder and what is inside it; every other path as it is.
    static func abbreviate(_ path: String, home: String = NSHomeDirectory()) -> String {
        let full = "/" + components(path).joined(separator: "/")
        let root = "/" + components(home).joined(separator: "/")
        if full == root && root != "/" { return "~" }
        if root != "/", full.hasPrefix(root + "/") { return "~" + full.dropFirst(root.count) }
        return full
    }

    /// Whether moving or protecting `ancestor` covers `path`: the same path, or one inside it, per component.
    static func contains(_ ancestor: String, _ path: String) -> Bool {
        let a = components(ancestor), p = components(path)
        return p.count >= a.count && Array(p.prefix(a.count)) == a
    }

    // MARK: Covered items

    /// Candidate ID → the preview item that moves it along. Parents are IDs, never paths.
    static func coveringParents(_ preview: FfiPreview?) -> [String: FfiPreviewItem] {
        var map: [String: FfiPreviewItem] = [:]
        for item in preview?.items ?? [] {
            for covered in item.covers { map[covered.candidateId] = item }
        }
        return map
    }

    /// The selected parent to deselect so `child` stays; nil unless it is selected, so a stale view cannot add one.
    static func deselectTarget(for child: String, preview: FfiPreview?, selection: Set<String>) -> String? {
        guard let parent = coveringParents(preview)[child], selection.contains(parent.candidateId) else { return nil }
        return parent.candidateId
    }
}

// MARK: Kept-path panels

/// Which kept-path panel is open over a screen; the screen owns it, the model never does.
enum ProtectionPanel: Equatable {
    case none
    /// The saved rules: inspect and remove.
    case rules
    /// Smart Clean's groups, each with a switch.
    case groups
    /// The folders to leave alone.
    case folders
    /// The folders to look for projects in.
    case projectFolders
    /// Scope confirmation before "Always keep" for a discovered candidate.
    case keep(candidateID: String)
}

extension CleanReviewPresentation {
    /// The rule to focus after `removed` leaves the list: the one that took its place, else the one before it;
    /// nil when it was the last, so focus falls to Done.
    static func focusAfterRemoving(_ removed: String, from order: [String], remaining: [String]) -> String? {
        guard let index = order.firstIndex(of: removed) else { return remaining.first }
        let survivors = Set(remaining)
        let after = order[(index + 1)...].first(where: survivors.contains)
        return after ?? order[..<index].last(where: survivors.contains)
    }
}
