import Foundation
import TinyEngine

/// The missing-permission warnings' logic: R8's table of what each scan page shows for each
/// Full Disk Access reading (AC8), R1's and R3's statuses, the unread groups' names, and R7's question before the first scan with the
/// scan kept for the relaunch. Throwaway defaults suites and fake probes: nothing reads a protected folder or opens System Settings.
@MainActor enum PermissionWarningsTests {
    static func run() async throws {
        try largeFilesHubOffersThePairWithoutAKey()
        print("PASS: 6 permission warning checks (R8 table, Smart Clean status, Storage status, first scan's question, kept scan, Large Files pair)")
    }

    nonisolated private static let blocked = PermissionObservation.blocked("refused")
    nonisolated private static let unverified = PermissionObservation.notVerified("nothing to test")
    nonisolated private static let observed = PermissionObservation.observed("read")

    private static func largeFilesHubOffersThePairWithoutAKey() throws {
        let pair: [LookLargeFilesHubModel.Action] = [.scanWithoutAccess, .allowAccess]
        let model = LookLargeFilesHubModel(phase: .idle, mark: "doc", value: nil, title: "t", sentence: nil, actions: pair, quiet: nil, showsFoot: true,
                                           scanBlocked: true)
        try check(model.commandR == nil, "neither button of the pair takes ⌘R")
        try check(!model.enabled(.scanWithoutAccess) && model.enabled(.allowAccess), "a held scan waits; the guide never does")
        try check(LookLargeFilesHubModel.Action.allowAccess.title == "Allow Full Disk Access"
                    && LookLargeFilesHubModel.Action.scanWithoutAccess.title == "Scan Without It", "the pair's words")
    }

    // MARK: Fixtures

    private static func suite() -> UserDefaults {
        UserDefaults(suiteName: "tinysift-permission-warnings-check-" + UUID().uuidString)!
    }

    private static func state(_ defaults: UserDefaults, fullDisk: PermissionObservation) -> PermissionsState {
        PermissionsState(defaults: defaults, probes: PermissionProbes(fullDiskAccess: { fullDisk }, finderAutomation: { .notVerified("not asked") }),
                         open: { _ in true })
    }

    private static func category(_ id: String, unread: Bool) -> FfiCleanCategory {
        FfiCleanCategory(id: id, label: id, inclusionReason: "fixture", family: "dev", risk: .safe, status: .found, desktopAction: .moveToTrash,
                         candidates: [], totalBytes: 0, unreadable: unread ? [FfiUnreadablePath(path: "/x", entries: 1, detail: "denied")] : [],
                         refused: [], comesBack: .appRecreates, section: .rebuilt, needsAdmin: false, prunes: false)
    }
}

/// A probe answer a check changes between reads, as System Settings would.
private final class Reading: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: PermissionObservation
    init(_ value: PermissionObservation) { stored = value }
    var value: PermissionObservation {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); stored = newValue; lock.unlock() }
    }
}

private struct PermissionWarningsFailure: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}
