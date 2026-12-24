import Foundation
import Observation

// The guided first clean (spec 2026-12-24-onboarding-and-tour): the welcome card, Smart Clean's tile, then three steps on its sheet. Logic
// only: which step stands, when it shows, and what ends the flow. It never scans, ticks or cleans by itself.
//
// Public API
//   ScanInSheetSwitch / GuidedCleanSwitch   the two parts' switches (`DevFlag`)
//   GuidedClean                             the step the flow stands at
//   AppState.guidedStep                     the step to draw now; nil when nothing is
//   AppState.guided…()                      what the card's and the steps' buttons and the window's changes do to the flow

/// Part A: every scan of Smart Clean a person starts opens its sheet, which holds the Full Disk Access question and the progress. On in
/// development and canary builds only until the maintainer turns it on for release. Checks set `override`.
enum ScanInSheetSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.scanInSheet) }
}

/// Part B: the welcome and the steps. They point at the sheet Part A fills, so they need it.
enum GuidedCleanSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { ScanInSheetSwitch.isOn && (override ?? DevFlags.shared.isOn(.guidedClean)) }
}

@MainActor @Observable final class GuidedClean {
    enum Step: Int, CaseIterable, Sendable { case welcome, open, scan, choose, clean

        /// The steps the dots count: the welcome is one card on its own, not a step of the tour (owner, 2026-12-24).
        static let tour = allCases.filter { $0 != .welcome }
    }

    /// Where the flow goes on after macOS quits and reopens TinySift for Full Disk Access, and since when: `["step": Int, "at": Date]`.
    nonisolated static let resumeKey = "guidedCleanResumes"

    private(set) var step: Step?
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults) { self.defaults = defaults }

    /// A launch that finds neither the key every launch writes nor a stored look. Read before this launch writes either.
    nonisolated static func isFreshInstall(storedKeys: Set<String>) -> Bool {
        !storedKeys.contains(PermissionsState.introKey) && !storedKeys.contains(AppSettings.Key.look)
    }

    func go(to step: Step) { self.step = step }

    func end() {
        step = nil
        defaults.removeObject(forKey: Self.resumeKey)
    }

    /// The guide to Full Disk Access opened inside the flow: a relaunch goes on from here.
    func keepForRelaunch(now: Date = Date()) {
        if let step { defaults.set(["step": step.rawValue, "at": now], forKey: Self.resumeKey) }
    }

    /// The guide closed with TinySift still running: a later quit does not bring the flow back.
    func forgetRelaunch() { defaults.removeObject(forKey: Self.resumeKey) }

    /// At launch, once: the step to go on from, while the relaunch is as recent as a kept scan may be.
    func takeResume(now: Date = Date()) -> Step? {
        defer { forgetRelaunch() }
        guard let kept = defaults.dictionary(forKey: Self.resumeKey), let step = kept["step"] as? Int, let at = kept["at"] as? Date,
              (0...PermissionsState.pendingScanLifetime).contains(now.timeIntervalSince(at)) else { return nil }
        return Step(rawValue: step)
    }
}

extension AppState {
    /// The step to draw now. Between the scan step and the groups, while the question stands or the scan runs, none is.
    var guidedStep: GuidedClean.Step? {
        guard GuidedCleanSwitch.isOn, let step = guided.step, permissions.sheet == nil else { return nil }
        if step == .welcome { return boardSheet == nil ? .welcome : nil }
        if step == .open { return boardSheet == nil && clean.phase != .scanning && clean.phase != .executing ? .open : nil }
        guard boardSheet?.kind == .review, smartCleanFolder == nil, !boardAsksInSheet, clean.phase != .scanning, clean.phase != .executing else { return nil }
        let results = SmartCleanStatus.of(clean).mode == .results
        return (step == .scan) != results ? step : nil
    }

    /// The Full Disk Access question stands in the open Smart Clean sheet.
    var boardAsksInSheet: Bool { boardScanAskInSheet && boardScanAsks }

    /// This session's scan found groups to choose from.
    private var guidedHasGroups: Bool { BoardReview.make(clean: clean, busy: false, now: Date()).body == .groups }

    /// `Show Tour` can start: nothing scans, cleans or covers the board.
    var canShowTour: Bool { GuidedCleanSwitch.isOn && boardSheet == nil && smartCleanFolder == nil && !clean.isBusy }

    /// `Get Started`: the Full Disk Access guide first, where macOS has not granted it (owner, 2026-12-24), then the tile once the guide
    /// closes. `Not Now` leaves the first scan's own question standing.
    func guidedStart() {
        guidedBegin()
        guard permissions.asksBeforeScan else { return }
        permissions.showGuide(.fullDiskAccess)
        guided.keepForRelaunch()
    }

    /// The guide opened or closed. Closed before the scan, the flow goes on at the tile and a later quit ends it.
    func guidedPermissionChanged() {
        if permissions.sheet == nil, guided.step == .open { guided.forgetRelaunch() }
    }

    /// `Get Started`'s next step, and `Show Tour`: Smart Clean's tile, which the person presses, so they know where to come back to. No sheet opens
    /// by itself (owner, 2026-12-24).
    func guidedBegin() { guided.go(to: .open) }

    /// The sheet's own scan button was pressed: the step is done once the scan runs or its question stands.
    func guidedScanPressed() {
        guard guided.step == .scan, boardAsksInSheet || clean.phase == .scanning else { return }
        guided.go(to: .choose)
    }

    /// Next on the groups: Clean, unless nothing is ticked for it to take.
    func guidedNext() {
        if clean.selection.isEmpty { guided.end() } else { guided.go(to: .clean) }
    }

    /// Smart Clean's phase changed: a scan that found nothing, failed or was stopped leaves nothing to choose, and a Clean needs no guide.
    func guidedPhaseChanged() {
        guard let step = guided.step, step != .welcome else { return }
        if clean.phase == .executing { return guided.end() }
        guard step == .choose || step == .clean, clean.phase != .scanning, !boardScanAsks else { return }
        if clean.scanFailed || clean.stoppedScanSaid || !guidedHasGroups { guided.end() }
    }

    /// Another sheet opened, or the guided one closed. Closed while the scan runs or its question stands, the flow waits for its results.
    func guidedSheetChanged() {
        guard let step = guided.step else { return }
        switch boardSheet?.kind {
        case .review:
            // The tile was pressed: on to the scan, or to the groups when this session's scan already found some.
            if step == .open { guided.go(to: guidedHasGroups ? .choose : .scan) } else if step == .welcome { guided.end() }
        case nil: if step == .scan || step == .clean { guided.end() }
        default: guided.end()
        }
    }
}
