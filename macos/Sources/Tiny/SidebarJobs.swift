import Foundation

/// Work a feature is doing now (SR1): reading is a scan or a list read, writing is a
/// run that changes the Mac (Clean, Trash, uninstall, install, update). The row shows both as one spinner (SD28); the popover's
/// Disk item counts reads only.
enum SidebarJob: Equatable, Sendable {
    case reading, writing

    var isWriting: Bool { self == .writing }
}

/// How a feature's last job ended, kept on its row until the page is opened (SD17, SD19).
struct SidebarOutcome: Equatable, Sendable {
    /// Changes with each finished job, so the page counts as seen only for the outcome it showed.
    let id: String
    /// The result in words ("up to 1.6 GB"); nil when the job found nothing worth saying.
    let words: String?
    /// The job failed or could not read what it needed: the row shows the orange triangle.
    let failed: Bool

    static func result(_ id: String, _ words: String?) -> SidebarOutcome { SidebarOutcome(id: id, words: words, failed: false) }
    static func failure(_ id: String) -> SidebarOutcome { SidebarOutcome(id: id, words: nil, failed: true) }
}

/// What a CLEAN row draws at its right (SR1). An idle row draws nothing (SD22).
enum SidebarMark: Equatable, Sendable {
    /// A loading spinner while the row's features work, reading or writing alike, showing pending state rather than
    /// incremental progress. `count` is shown from two; the page shows how far.
    case running(count: Int)
    /// The result of a job that finished while another page was open (SD17).
    case result(String)
    /// A job that failed while another page was open (SD19).
    case failed

    /// One rule for every row: an unseen failure, then a running job, then an unseen result.
    static func make(jobs: [SidebarJob], outcome: SidebarOutcome?, seen: Bool) -> SidebarMark? {
        let unseen = seen ? nil : outcome
        if unseen?.failed == true { return .failed }
        if !jobs.isEmpty { return .running(count: jobs.count) }
        if let words = unseen?.words { return .result(words) }
        return nil
    }

    /// Two features on one row (Storage with Applications): an unseen failure of either, then their jobs counted together, then the
    /// first one's result.
    static func merged(_ first: SidebarMark?, _ second: SidebarMark?) -> SidebarMark? {
        if first == .failed || second == .failed { return .failed }
        let running = [first, second].reduce(0) { total, mark in if case .running(let count)? = mark { total + count } else { total } }
        if running > 0 { return .running(count: running) }
        return first ?? second
    }

    /// What VoiceOver adds after the row's name.
    var spoken: String {
        switch self {
        case .running(let count): count > 1 ? "Running, \(count) jobs" : "Running"
        case .result(let words): CleanSizeMark.spoken(written: words)
        case .failed: "Couldn't finish"
        }
    }
}
