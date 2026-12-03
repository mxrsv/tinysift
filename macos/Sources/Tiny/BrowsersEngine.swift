import Foundation
import TinyEngine

// The Browsers page's engine calls (R4, R5, R6, R7; task
// 08). The scan is core's `browsers_scan`; a profile's caches and offline data are Clean categories and go through `CleanEngine`.
// The privacy write is core's `browsers_clean_privacy`: its consent is the scan `generation` and one profile, never an item, and core
// takes exactly the cookies and history rows that scan counted, after a backup reaches the Trash. Its Undo lasts until the profile's
// next scan (B25), so the page never rescans while it offers Undo.
//
// Public API
//   BrowsersEngine                       the scan, the privacy write and its Undo
//   BrowserPrivacyRun                    what a privacy write took, and the id its Undo names

/// What one profile's privacy write took: the cookies and history entries core removed, and the id its Undo names (nil when nothing
/// changed or core could not keep the Undo record).
struct BrowserPrivacyRun: Equatable, Sendable {
    let undoID: String?
    let cookies: UInt64
    let historyEntries: UInt64
}

protocol BrowsersEngine: Sendable {
    /// Read-only: installed browsers, their profiles, privacy counts, cache sizes and extensions, under one `generation`.
    func browsersScan(token: CancellationToken, progress: any ProgressListener) async throws -> FfiBrowsersReport
    /// Read-only and ungated: the browsers a scan would list (kind, name, bundle id), in its order, with no profile database opened.
    func browsersDiscover() async throws -> [FfiDiscoveredBrowser]
    /// Removes the tracker and old cookies and the history older than 90 days that the scan `generation` counted for one profile;
    /// core refuses a running browser (`BrowserPrivacyRefused(.running)`) and a spent or stale generation (`PreviewInvalid`).
    func cleanBrowserPrivacy(generation: UInt64, kind: FfiBrowserKind, profileID: String) async throws -> BrowserPrivacyRun
    /// Puts back the files a privacy write changed, while the browser stays quit and until the next scan (B10, B25).
    func undoBrowserPrivacy(kind: FfiBrowserKind, profileID: String, undoID: String) async throws
}

extension Engine: BrowsersEngine {
    func cleanBrowserPrivacy(generation: UInt64, kind: FfiBrowserKind, profileID: String) async throws -> BrowserPrivacyRun {
        let report = try await browsersCleanPrivacy(generation: generation, kind: kind, profileId: profileID)
        return BrowserPrivacyRun(undoID: report.undoId, cookies: report.removedCookies, historyEntries: report.removedHistoryEntries)
    }

    func undoBrowserPrivacy(kind: FfiBrowserKind, profileID: String, undoID: String) async throws {
        _ = try await browsersUndoPrivacy(kind: kind, profileId: profileID, undoId: undoID)
    }
}
